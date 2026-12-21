import Foundation
import Observation

/// Coordinates incremental local SQLite mirroring and offline scrobble flushing.
/// Strategy:
/// 1. Flush any queued local scrobbles to `POST /1/submit-listens` (batches up to 500).
/// 2. Attempt incremental cursor sync via `GET /api/sync/listens?after_id=...` (requires token + backend patch).
/// 3. If `/api/sync/listens` returns 404 (or no token is set), fall back seamlessly to
///    paginating `GET /api/users/{username}/recent?limit=100` until caught up with local SQLite!
@MainActor
@Observable
final class SyncEngine {
    private(set) var status = SyncStatus()
    private(set) var pendingCount: Int = 0
    private(set) var cachedReportCount: Int = 0
    private(set) var libraryRevision: Int = 0
    private(set) var hasMoreRemoteHistory: Bool = false

    private let database: RewindDatabase
    private let apiClient: RewindAPIClient
    private var syncTask: Task<Void, Never>?
    private var nextPublicRecentPage: Int = 2

    /// How long a server report is considered current before a non-forced reload refetches it.
    private static let reportFreshness: TimeInterval = 60
    private var lastRemoteFetch: [String: Date] = [:]
    private var inFlightReports: [String: Any] = [:]

    init(database: RewindDatabase, apiClient: RewindAPIClient) {
        self.database = database
        self.apiClient = apiClient
    }

    func markLibraryUpdated() {
        libraryRevision += 1
    }

    func refreshLocalCounters() async {
        do {
            let count = try await database.totalListenCount()
            let pending = try await database.pendingScrobbleCount()
            let reports = try await database.cachedReportCount()
            let lastSyncRaw = try await database.syncValue(for: "last_sync_at")
            let syncSupported = try await database.syncValue(for: "server_supports_sync_api") == "1"
            let remoteTotal = try await database.syncValue(for: "total_remote_count").flatMap(Int.init)
            let loadedPages = try await database.syncValue(for: "recent_pages_loaded").flatMap(Int.init) ?? 1

            status.syncedCount = count
            status.totalRemoteCount = remoteTotal
            status.lastSyncedAt = RewindDateParser.parse(lastSyncRaw)
            status.usesSyncEndpoint = syncSupported
            pendingCount = pending
            cachedReportCount = reports
            nextPublicRecentPage = max(loadedPages + 1, 2)
            if let remoteTotal {
                hasMoreRemoteHistory = count < remoteTotal
            }
        } catch {
            status.lastError = error.localizedDescription
        }
    }

    func sync(username: String, hasAPIToken: Bool, fullResync: Bool = false) async {
        guard !username.isEmpty else { return }
        if status.isSyncing {
            await syncTask?.value
            return
        }

        let task = Task {
            await performSync(username: username, hasAPIToken: hasAPIToken, fullResync: fullResync)
        }
        syncTask = task
        await task.value
        syncTask = nil
    }

    /// Flushes queued Apple Music / offline scrobbles to Rewind's `/1/submit-listens`.
    @discardableResult
    func flushPendingScrobbles(hasAPIToken: Bool) async -> Int {
        guard hasAPIToken else { return 0 }
        var totalFlushed = 0

        while true {
            guard let batch = try? await database.fetchPendingScrobbles(limit: 200), !batch.isEmpty else {
                break
            }
            do {
                try await apiClient.submitScrobbles(batch)
                // Also mirror immediately into local SQLite so the user sees them right away.
                let localInserts = batch.map {
                    ListenInsert(
                        remoteID: nil,
                        artistName: $0.artistName,
                        trackName: $0.trackName,
                        releaseName: $0.releaseName,
                        durationMs: $0.durationMs,
                        isrc: $0.isrc,
                        externalID: $0.externalID,
                        source: $0.source,
                        playedAt: $0.playedAt,
                        artworkURL: $0.artworkURL
                    )
                }
                try await database.upsertListens(localInserts)
                try await database.removePendingScrobbles(ids: batch.map(\.id))
                totalFlushed += batch.count
                libraryRevision += 1
            } catch {
                try? await database.markPendingScrobblesFailed(
                    ids: batch.map(\.id),
                    error: error.localizedDescription
                )
                status.lastError = error.localizedDescription
                break
            }
        }

        pendingCount = (try? await database.pendingScrobbleCount()) ?? 0
        return totalFlushed
    }

    private func performSync(username: String, hasAPIToken: Bool, fullResync: Bool) async {
        status.isSyncing = true
        status.lastError = nil
        defer { status.isSyncing = false }

        if fullResync {
            try? await database.clearLibrary()
            status.syncedCount = 0
            invalidateReportFreshness()
        }
        let countBeforeSync = (try? await database.totalListenCount()) ?? 0

        // Step 1: Flush offline scrobbles first so the server has our latest local plays.
        if hasAPIToken {
            _ = await flushPendingScrobbles(hasAPIToken: true)
        }

        // Step 2: Try fast incremental `/api/sync/listens` if we have an API token.
        if hasAPIToken {
            do {
                try await syncViaCursorEndpoint()
                try? await database.setSyncValue("1", for: "server_supports_sync_api")
                try? await database.setSyncValue(RewindDateParser.isoString(from: .now), for: "last_sync_at")
                status.usesSyncEndpoint = true
                await refreshLocalCounters()
                finishSync(countBefore: countBeforeSync)
                return
            } catch RewindAPIError.notFound {
                // Server doesn't have the sync patch yet -> transparently fall back to public `/recent`.
                try? await database.setSyncValue("0", for: "server_supports_sync_api")
                status.usesSyncEndpoint = false
            } catch {
                status.lastError = error.localizedDescription
                await refreshLocalCounters()
                return
            }
        }

        // Step 3: Fallback to public `/api/users/{username}/recent` pagination.
        do {
            try await syncViaPublicRecent(username: username, fullResync: fullResync)
            try? await database.setSyncValue(RewindDateParser.isoString(from: .now), for: "last_sync_at")
            await refreshLocalCounters()
            finishSync(countBefore: countBeforeSync)
        } catch {
            status.lastError = error.localizedDescription
            await refreshLocalCounters()
        }
    }

    /// New plays change server-side stats, so drop report freshness before views reload;
    /// when nothing changed, skip the revision bump entirely so no screen reloads for nothing.
    private func finishSync(countBefore: Int) {
        guard status.syncedCount != countBefore else { return }
        invalidateReportFreshness()
        libraryRevision += 1
    }

    private func syncViaCursorEndpoint() async throws {
        var cursor = (try? await database.syncValue(for: "last_remote_id")).flatMap(Int64.init) ?? 0

        while !Task.isCancelled {
            let batch = try await apiClient.fetchSyncBatch(afterID: cursor, limit: 1000)
            try await database.setSyncValue(String(batch.total), for: "total_remote_count")
            status.totalRemoteCount = batch.total

            let inserts = batch.listens.compactMap { $0.toInsert() }
            if !inserts.isEmpty {
                try await database.upsertListens(inserts)
                status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
                libraryRevision += 1
            }

            if let nextID = batch.nextAfterID, nextID > cursor {
                cursor = nextID
                try await database.setSyncValue(String(cursor), for: "last_remote_id")
            } else if let maxID = batch.listens.map(\.id).max(), maxID > cursor {
                cursor = maxID
                try await database.setSyncValue(String(cursor), for: "last_remote_id")
            }

            if !batch.hasMore || batch.listens.isEmpty {
                break
            }
        }
    }

    private func syncViaPublicRecent(username: String, fullResync: Bool) async throws {
        // On-demand strategy: pull only the latest page (100 plays) on startup/refresh so launch is instant
        // and we never choke trying to download 100k+ plays up front. Older pages load on demand in History.
        let maxPages = fullResync ? 40 : 1
        var page = 1

        while page <= maxPages && !Task.isCancelled {
            let response = try await apiClient.fetchRecent(username: username, page: page, limit: 100)
            try await database.setSyncValue(String(response.total), for: "total_remote_count")
            status.totalRemoteCount = response.total

            let inserts = response.listens.compactMap { $0.toInsert() }
            if inserts.isEmpty {
                hasMoreRemoteHistory = false
                break
            }

            try await database.upsertListens(inserts)
            let previousTotal = status.syncedCount
            let localTotal = (try? await database.totalListenCount()) ?? status.syncedCount
            status.syncedCount = localTotal
            hasMoreRemoteHistory = localTotal < response.total
            if localTotal != previousTotal {
                libraryRevision += 1
            }

            if fullResync {
                try await database.setSyncValue(String(page), for: "recent_pages_loaded")
                nextPublicRecentPage = page + 1
            }

            if page * response.limit >= response.total {
                hasMoreRemoteHistory = false
                break
            }
            page += 1
        }
    }

    /// Loads the next page of historical scrobbles from Rewind on demand as the user scrolls History.
    @discardableResult
    func loadMoreRemoteHistory(username: String) async -> Int {
        guard !username.isEmpty, hasMoreRemoteHistory, !status.usesSyncEndpoint else { return 0 }
        let pageToFetch = nextPublicRecentPage
        do {
            let response = try await apiClient.fetchRecent(username: username, page: pageToFetch, limit: 100)
            let inserts = response.listens.compactMap { $0.toInsert() }
            if inserts.isEmpty {
                hasMoreRemoteHistory = false
                return 0
            }
            try await database.upsertListens(inserts)
            try await database.setSyncValue(String(pageToFetch), for: "recent_pages_loaded")
            try await database.setSyncValue(String(response.total), for: "total_remote_count")
            nextPublicRecentPage = pageToFetch + 1
            status.totalRemoteCount = response.total
            status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
            hasMoreRemoteHistory = (pageToFetch * response.limit) < response.total
            libraryRevision += 1
            return inserts.count
        } catch {
            return 0
        }
    }

    // MARK: - Unified On-Demand Fetch + Local SQLite Report Cache

    func cachedStats(range: StatsRange, limit: Int) async -> ListeningStats? {
        try? await database.loadCachedReport(ListeningStats.self, forKey: "stats:\(range.rawValue):\(limit)")
    }

    /// Fetches authoritative server stats (`7d`/`30d`/`90d`/`365d`/`all`) and persists them locally.
    /// Uses an independent task so SwiftUI `.refreshable` bounce cancellations don't abort in-flight requests.
    /// Unless `force` is set, a report fetched within the last minute is served from SQLite instead of
    /// hitting the network again, and concurrent identical requests share one HTTP call.
    func refreshStats(username: String, range: StatsRange, limit: Int, force: Bool = false) async -> ListeningStats? {
        guard !username.isEmpty else { return nil }
        let key = "stats:\(range.rawValue):\(limit)"
        return await remoteReport(key: key, force: force) { [apiClient, database] in
            guard let remote = try? await apiClient.fetchStats(username: username, range: range, limit: limit) else {
                return nil
            }
            try? await database.saveCachedReport(remote, forKey: key)
            return remote
        }
    }

    func cachedArtistReport(artist: String, year: Int?) async -> ArtistReport? {
        let key = Self.artistCacheKey(artist: artist, year: year)
        return try? await database.loadCachedReport(ArtistReport.self, forKey: key)
    }

    /// Pulls complete server data for an artist (summary, year chart, all tracks, all albums, recent)
    /// and caches both the report and its recent listens in SQLite.
    func fetchAndCacheArtistReport(
        username: String,
        artist: String,
        year: Int?,
        force: Bool = false
    ) async -> ArtistReport? {
        guard !username.isEmpty else { return nil }
        let key = Self.artistCacheKey(artist: artist, year: year)
        return await remoteReport(key: key, force: force) { [apiClient, database] in
            guard let report = try? await apiClient.fetchArtistReport(username: username, artist: artist, year: year) else {
                return nil
            }
            try? await database.saveCachedReport(report, forKey: key)
            // Also cache under canonical artist casing if different.
            let canonicalKey = Self.artistCacheKey(artist: report.artistName, year: report.selectedYear)
            if canonicalKey != key {
                try? await database.saveCachedReport(report, forKey: canonicalKey)
            }
            try? await self.mirrorReportListens(report.recent)
            return report
        }
    }

    func cachedAlbumReport(artist: String, release: String) async -> AlbumReport? {
        let key = Self.albumCacheKey(artist: artist, release: release)
        return try? await database.loadCachedReport(AlbumReport.self, forKey: key)
    }

    func fetchAndCacheAlbumReport(
        username: String,
        artist: String,
        release: String,
        force: Bool = false
    ) async -> AlbumReport? {
        guard !username.isEmpty else { return nil }
        let key = Self.albumCacheKey(artist: artist, release: release)
        return await remoteReport(key: key, force: force) { [apiClient, database] in
            guard let report = try? await apiClient.fetchAlbumReport(username: username, artist: artist, album: release) else {
                return nil
            }
            try? await database.saveCachedReport(report, forKey: key)
            try? await self.mirrorReportListens(report.recent)
            return report
        }
    }

    func cachedTrackReport(artist: String, track: String) async -> TrackReport? {
        let key = Self.trackCacheKey(artist: artist, track: track)
        return try? await database.loadCachedReport(TrackReport.self, forKey: key)
    }

    func fetchAndCacheTrackReport(
        username: String,
        artist: String,
        track: String,
        force: Bool = false
    ) async -> TrackReport? {
        guard !username.isEmpty else { return nil }
        let key = Self.trackCacheKey(artist: artist, track: track)
        return await remoteReport(key: key, force: force) { [apiClient, database] in
            guard let report = try? await apiClient.fetchTrackReport(username: username, artist: artist, track: track) else {
                return nil
            }
            try? await database.saveCachedReport(report, forKey: key)
            try? await self.mirrorReportListens(report.recent)
            return report
        }
    }

    /// Shared fetch pipeline for every on-demand report:
    /// - serves the SQLite copy when it was refreshed less than `reportFreshness` ago (unless forced),
    /// - coalesces concurrent requests for the same key into one HTTP call,
    /// - runs in an unstructured task so `.refreshable` / `.task` cancellation never aborts the request.
    /// Returns `nil` when the fetch fails so callers keep whatever they are already showing.
    private func remoteReport<T: Codable & Sendable>(
        key: String,
        force: Bool,
        fetch: @escaping @MainActor () async -> T?
    ) async -> T? {
        if !force,
           let fetchedAt = lastRemoteFetch[key],
           Date.now.timeIntervalSince(fetchedAt) < Self.reportFreshness,
           let cached = try? await database.loadCachedReport(T.self, forKey: key)
        {
            return cached
        }
        if let existing = inFlightReports[key] as? Task<T?, Never> {
            return await existing.value
        }
        let task = Task { await fetch() }
        inFlightReports[key] = task
        let result = await task.value
        inFlightReports[key] = nil
        if result != nil {
            lastRemoteFetch[key] = .now
            cachedReportCount = (try? await database.cachedReportCount()) ?? cachedReportCount
        }
        return result
    }

    /// Forgets report freshness so the next view reload refetches from the server.
    private func invalidateReportFreshness() {
        lastRemoteFetch.removeAll()
    }

    private func mirrorReportListens(_ listens: [Listen]) async throws {
        guard !listens.isEmpty else { return }
        let inserts = listens.map {
            ListenInsert(
                remoteID: $0.remoteID,
                artistName: $0.artistName,
                trackName: $0.trackName,
                releaseName: $0.releaseName,
                durationMs: $0.durationMs,
                isrc: $0.isrc,
                externalID: $0.externalID,
                source: $0.source,
                playedAt: $0.playedAt,
                artworkURL: $0.artworkURL
            )
        }
        try await database.upsertListens(inserts)
        status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
    }

    private static func artistCacheKey(artist: String, year: Int?) -> String {
        "artist:\(artist.lowercased()):\(year.map(String.init) ?? "all")"
    }

    private static func albumCacheKey(artist: String, release: String) -> String {
        "album:\(artist.lowercased())::\(release.lowercased())"
    }

    private static func trackCacheKey(artist: String, track: String) -> String {
        "track:\(artist.lowercased())::\(track.lowercased())"
    }
}
