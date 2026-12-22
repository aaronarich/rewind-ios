import Foundation
import Observation

/// Coordinates two-phase incremental SQLite mirroring and offline scrobble flushing:
///
/// **Phase 1 — Fast Head Sync (`sync`):**
/// - Flushes queued local Apple Music scrobbles to `POST /1/submit-listens`.
/// - Pulls any new listens from the web app since the last sync so Overview & History stay
///   immediately up to date (catching up across multiple pages if needed, without blocking on
///   tens of thousands of older listens).
///
/// **Phase 2 — Automatic Full Incremental Backfill (`startAutomaticBackfillIfNeeded`):**
/// - Quietly walks through the rest of the user's web database all the way back to track #1
///   (zero 4,000-track cap!), persisting progress after every batch so launches, background tasks,
///   and rate-limit pauses resume seamlessly without skipping a single listen.
/// - Works with BOTH the fast `/api/sync/listens` cursor endpoint (1,000 plays/req) AND an
///   unpatched Rewind server's `/api/users/{username}/recent` endpoint (drift-safe paging +
///   polite rate-limit pacing).
@MainActor
@Observable
final class SyncEngine {
    struct Configuration: Sendable {
        /// Polite delay between public `/recent` backfill requests so we stay well below Rewind's
        /// 60 req/min public-api throttle and leave headroom for live browsing and Now Playing.
        var publicBackfillDelay: Duration = .milliseconds(1_500)
        /// Delay between `/api/sync/listens` cursor batches (120 req/min bucket).
        var cursorBackfillDelay: Duration = .milliseconds(250)
        /// Default cooldown after a 429 response when no `Retry-After` header is present.
        var rateLimitBaseCooldown: TimeInterval = 20
        /// Maximum pages pulled during a single foreground head catch-up before handing off.
        var maxHeadCatchUpPages: Int = 25
        /// Maximum batches pulled in one foreground cursor sync before handing off to backfill.
        var maxHeadCursorBatches: Int = 2
        /// How many newly backfilled rows trigger a coarse `archiveRevision` bump for History/Search.
        var archiveRevisionStride: Int = 1_000
    }

    private(set) var status = SyncStatus()
    private(set) var pendingCount: Int = 0
    private(set) var cachedReportCount: Int = 0
    /// Bumps when head listens or user mutations change (Overview, Library, History, Search reload).
    private(set) var libraryRevision: Int = 0
    /// Bumps coarsely during deep historical backfill (History, Search, Settings reload without re-fetching Overview stats).
    private(set) var archiveRevision: Int = 0
    private(set) var hasMoreRemoteHistory: Bool = false

    private let database: RewindDatabase
    private let apiClient: RewindAPIClient
    private let config: Configuration

    private var syncTask: Task<Void, Never>?
    private var backfillTask: Task<Void, Never>?
    private var nextPublicRecentPage: Int = 2
    private var backfillAnchorTotal: Int = 0
    private var activeBackfillAccountKey: String?

    /// How long a server report is considered current before a non-forced reload refetches it.
    private static let reportFreshness: TimeInterval = 60
    private var lastRemoteFetch: [String: Date] = [:]
    private var inFlightReports: [String: Any] = [:]

    private static let publicPageSize = 100
    private static let cursorBatchSize = 1_000

    init(
        database: RewindDatabase,
        apiClient: RewindAPIClient,
        configuration: Configuration = Configuration()
    ) {
        self.database = database
        self.apiClient = apiClient
        self.config = configuration
    }

    func markLibraryUpdated() {
        libraryRevision += 1
        archiveRevision += 1
    }

    func cancelBackgroundBackfill() {
        backfillTask?.cancel()
        backfillTask = nil
        status.isBackfilling = false
        activeBackfillAccountKey = nil
    }

    func refreshLocalCounters() async {
        do {
            let count = try await database.totalListenCount()
            let pending = try await database.pendingScrobbleCount()
            let reports = try await database.cachedReportCount()
            let lastSyncRaw = try await database.syncValue(for: "last_sync_at")
            let syncSupported = try await database.syncValue(for: "server_supports_sync_api") == "1"
            let remoteTotal = try await database.syncValue(for: "total_remote_count").flatMap(Int.init)
            let savedBackfillPage = try await database.syncValue(for: "backfill_next_page").flatMap(Int.init)
            let legacyLoadedPages = try await database.syncValue(for: "recent_pages_loaded").flatMap(Int.init)
            let savedNextPage = savedBackfillPage ?? legacyLoadedPages.map { $0 + 1 } ?? 2
            let savedAnchor = try await database.syncValue(for: "backfill_anchor_total").flatMap(Int.init)
                ?? remoteTotal ?? 0
            let savedComplete = try await database.syncValue(for: "backfill_complete") == "1"
            let retryAfterRaw = try await database.syncValue(for: "backfill_retry_after").flatMap(Double.init)

            status.syncedCount = count
            status.totalRemoteCount = remoteTotal
            status.lastSyncedAt = RewindDateParser.parse(lastSyncRaw)
            status.usesSyncEndpoint = syncSupported
            status.backfillComplete = savedComplete
            if let retryAfterRaw {
                let until = Date(timeIntervalSince1970: retryAfterRaw)
                status.backfillPausedUntil = until > .now ? until : nil
            } else {
                status.backfillPausedUntil = nil
            }
            pendingCount = pending
            cachedReportCount = reports
            nextPublicRecentPage = max(savedNextPage, 2)
            backfillAnchorTotal = savedAnchor
            if let remoteTotal {
                hasMoreRemoteHistory = !savedComplete && count < remoteTotal
            } else {
                hasMoreRemoteHistory = false
            }
        } catch {
            status.lastError = error.localizedDescription
        }
    }

    /// Runs head sync immediately and automatically starts/resumes full incremental backfill
    /// if the local SQLite mirror hasn't yet caught up to the entire web database.
    ///
    /// - Parameters:
    ///   - fullResync: Resets backfill cursors to re-walk the entire archive from page 1.
    ///   - wipeLocalFirst: When true alongside `fullResync`, clears local SQLite first (destructive rebuild).
    ///     Defaults to `false` so re-syncing streams updates in place without blanking the UI!
    ///   - autoBackfill: Starts the non-blocking automatic incremental backfill loop after head sync.
    func sync(
        username: String,
        hasAPIToken: Bool,
        fullResync: Bool = false,
        wipeLocalFirst: Bool = false,
        autoBackfill: Bool = true
    ) async {
        guard !username.isEmpty else { return }
        if status.isSyncing {
            await syncTask?.value
            return
        }

        if fullResync {
            cancelBackgroundBackfill()
        }

        let task = Task {
            await performHeadSync(
                username: username,
                hasAPIToken: hasAPIToken,
                fullResync: fullResync,
                wipeLocalFirst: wipeLocalFirst
            )
        }
        syncTask = task
        await task.value
        syncTask = nil

        if autoBackfill, status.lastError == nil {
            startAutomaticBackfillIfNeeded(username: username, hasAPIToken: hasAPIToken)
        }
    }

    /// Runs a bounded incremental backfill chunk suitable for iOS `BGAppRefreshTask` / `BGProcessingTask`
    /// or deterministic tests, returning the total number of listens processed in this pass.
    @discardableResult
    func runIncrementalBackfillBatch(
        username: String,
        hasAPIToken: Bool,
        maxRequests: Int? = nil,
        respectRateLimitWait: Bool = true
    ) async -> Int {
        guard !username.isEmpty else { return 0 }
        await refreshLocalCounters()
        guard !status.backfillComplete else { return 0 }

        if let pausedUntil = status.backfillPausedUntil, pausedUntil > .now {
            guard respectRateLimitWait else { return 0 }
            let waitSeconds = pausedUntil.timeIntervalSinceNow
            if waitSeconds > 0 {
                try? await Task.sleep(for: .seconds(waitSeconds))
                guard !Task.isCancelled else { return 0 }
            }
            status.backfillPausedUntil = nil
            try? await database.setSyncValue(nil, for: "backfill_retry_after")
        }

        status.isBackfilling = true
        defer { status.isBackfilling = false }

        if hasAPIToken && status.usesSyncEndpoint {
            return await backfillViaCursorEndpoint(maxRequests: maxRequests)
        } else {
            return await backfillViaPublicRecent(username: username, maxRequests: maxRequests)
        }
    }

    /// Starts (or keeps running) the automatic low-priority incremental backfill task that walks
    /// all the way back to track #1 without blocking foreground UI.
    func startAutomaticBackfillIfNeeded(username: String, hasAPIToken: Bool) {
        guard !username.isEmpty else { return }
        let needsBackfill: Bool = {
            if !status.backfillComplete {
                if let total = status.totalRemoteCount {
                    return total > 0 && (status.syncedCount < total || !status.backfillComplete)
                }
                return true
            }
            if let total = status.totalRemoteCount, status.syncedCount < total {
                return true
            }
            return false
        }()
        guard needsBackfill else { return }

        let accountKey = "\(username.lowercased())|\(hasAPIToken)"
        if backfillTask != nil, activeBackfillAccountKey == accountKey {
            return
        }

        cancelBackgroundBackfill()
        activeBackfillAccountKey = accountKey
        backfillTask = Task { [weak self] in
            guard let self else { return }
            // Ensure `backfill_complete` is cleared if remote total outgrew local count.
            if self.status.backfillComplete,
               let total = self.status.totalRemoteCount,
               self.status.syncedCount < total
            {
                try? await self.database.setSyncValue("0", for: "backfill_complete")
                self.status.backfillComplete = false
            }
            _ = await self.runIncrementalBackfillBatch(
                username: username,
                hasAPIToken: hasAPIToken,
                maxRequests: nil,
                respectRateLimitWait: true
            )
            self.backfillTask = nil
            self.activeBackfillAccountKey = nil
        }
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

    // MARK: - Phase 1: Fast Head Sync

    private func performHeadSync(
        username: String,
        hasAPIToken: Bool,
        fullResync: Bool,
        wipeLocalFirst: Bool
    ) async {
        status.isSyncing = true
        status.lastError = nil
        status.backfillPausedUntil = nil
        try? await database.setSyncValue(nil, for: "backfill_retry_after")
        defer { status.isSyncing = false }

        if fullResync {
            if wipeLocalFirst {
                try? await database.clearLibrary()
                status.syncedCount = 0
            } else {
                try? await database.setSyncValue("0", for: "last_remote_id")
                try? await database.setSyncValue("2", for: "backfill_next_page")
                try? await database.setSyncValue("0", for: "backfill_complete")
            }
            nextPublicRecentPage = 2
            status.backfillComplete = false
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
                try await syncHeadViaCursorEndpoint(username: username, countBefore: countBeforeSync)
                try? await database.setSyncValue("1", for: "server_supports_sync_api")
                try? await database.setSyncValue(RewindDateParser.isoString(from: .now), for: "last_sync_at")
                status.usesSyncEndpoint = true
                await refreshLocalCounters()
                finishHeadSync(countBefore: countBeforeSync)
                return
            } catch RewindAPIError.notFound {
                try? await database.setSyncValue("0", for: "server_supports_sync_api")
                status.usesSyncEndpoint = false
            } catch {
                status.lastError = error.localizedDescription
                await refreshLocalCounters()
                return
            }
        }

        // Step 3: Public `/api/users/{username}/recent` head catch-up (works on stock Rewind servers).
        do {
            try await syncHeadViaPublicRecent(username: username, countBefore: countBeforeSync, fullResync: fullResync)
            try? await database.setSyncValue(RewindDateParser.isoString(from: .now), for: "last_sync_at")
            await refreshLocalCounters()
            finishHeadSync(countBefore: countBeforeSync)
        } catch {
            status.lastError = error.localizedDescription
            await refreshLocalCounters()
        }
    }

    /// New head plays change server-side stats, so drop report freshness before views reload;
    /// when nothing changed, skip the revision bump entirely so no screen reloads for nothing.
    private func finishHeadSync(countBefore: Int) {
        guard status.syncedCount != countBefore else { return }
        invalidateReportFreshness()
        libraryRevision += 1
        archiveRevision += 1
    }

    private func syncHeadViaCursorEndpoint(username: String, countBefore: Int) async throws {
        var cursor = (try? await database.syncValue(for: "last_remote_id")).flatMap(Int64.init) ?? 0

        // On an empty initial sync, grab page 1 of public `/recent` first (best-effort) so
        // newest plays render immediately while the cursor streams from listen #1 forward.
        if countBefore == 0 && cursor == 0 {
            if let head = try? await apiClient.fetchRecent(username: username, page: 1, limit: Self.publicPageSize) {
                let headInserts = head.listens.compactMap { $0.toInsert() }
                if !headInserts.isEmpty {
                    _ = try? await database.upsertListens(headInserts)
                }
            }
        }

        var batches = 0
        var hasMore = false

        while batches < config.maxHeadCursorBatches && !Task.isCancelled {
            let batch = try await apiClient.fetchSyncBatch(afterID: cursor, limit: Self.cursorBatchSize)
            try await database.setSyncValue(String(batch.total), for: "total_remote_count")
            status.totalRemoteCount = batch.total

            let inserts = batch.listens.compactMap { $0.toInsert() }
            if !inserts.isEmpty {
                try await database.upsertListens(inserts)
                status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
            }

            if let nextID = batch.nextAfterID, nextID > cursor {
                cursor = nextID
                try await database.setSyncValue(String(cursor), for: "last_remote_id")
            } else if let maxID = batch.listens.map(\.id).max(), maxID > cursor {
                cursor = maxID
                try await database.setSyncValue(String(cursor), for: "last_remote_id")
            }

            batches += 1
            hasMore = batch.hasMore && !batch.listens.isEmpty
            if !hasMore {
                break
            }
        }

        try await database.setSyncValue(hasMore ? "0" : "1", for: "backfill_complete")
        status.backfillComplete = !hasMore
        hasMoreRemoteHistory = hasMore
    }

    /// Catches up all new listens since the newest locally mirrored play (even if >100 plays occurred
    /// while offline!), then hands off older historical pages to `backfillViaPublicRecent`.
    private func syncHeadViaPublicRecent(username: String, countBefore: Int, fullResync: Bool) async throws {
        let newestLocalBefore = fullResync ? nil : (try? await database.latestPlayedAt())
        let hadPriorBackfillState = (try? await database.syncValue(for: "backfill_next_page")) != nil
        var page = 1

        while page <= config.maxHeadCatchUpPages && !Task.isCancelled {
            let response = try await apiClient.fetchRecent(
                username: username,
                page: page,
                limit: Self.publicPageSize
            )
            try await database.setSyncValue(String(response.total), for: "total_remote_count")
            status.totalRemoteCount = response.total

            let inserts = response.listens.compactMap { $0.toInsert() }
            if inserts.isEmpty {
                try await markBackfillComplete(total: response.total)
                return
            }

            let changed = try await database.upsertListens(inserts)
            let localTotal = (try? await database.totalListenCount()) ?? status.syncedCount
            status.syncedCount = localTotal

            let reachedEnd = page * response.limit >= response.total
            if reachedEnd {
                try await markBackfillComplete(total: response.total)
                return
            }

            // Initialize backfill cursor on first ever sync or full resync.
            if !hadPriorBackfillState || fullResync || countBefore == 0 {
                let nextPage = page + 1
                try await database.setSyncValue(String(nextPage), for: "backfill_next_page")
                try await database.setSyncValue(String(response.total), for: "backfill_anchor_total")
                try await database.setSyncValue("0", for: "backfill_complete")
                nextPublicRecentPage = nextPage
                backfillAnchorTotal = response.total
                status.backfillComplete = false
                hasMoreRemoteHistory = localTotal < response.total
                // First sync only needs page 1 in the blocking head pass; backfill pulls pages 2…end!
                return
            }

            // On incremental head catch-up: stop as soon as we overlap previously synced plays.
            if let newestLocalBefore {
                let oldestInPage = inserts.map(\.playedAt).min()
                if (oldestInPage ?? .distantPast) <= newestLocalBefore || changed == 0 {
                    // Check if remote now has more plays than we have locally (still need backfill).
                    let alreadyComplete = (try? await database.syncValue(for: "backfill_complete")) == "1"
                    hasMoreRemoteHistory = !alreadyComplete && localTotal < response.total
                    return
                }
            } else {
                return
            }

            page += 1
        }
    }

    // MARK: - Phase 2: Automatic Full Incremental Backfill (Zero 4,000-Track Ceiling)

    private func backfillViaCursorEndpoint(maxRequests: Int?) async -> Int {
        var cursor = (try? await database.syncValue(for: "last_remote_id")).flatMap(Int64.init) ?? 0
        var requestsDone = 0
        var processedRows = 0
        var rowsSinceRevision = 0
        var retryAttempt = 0

        while !Task.isCancelled {
            if let maxRequests, requestsDone >= maxRequests { break }

            do {
                let batch = try await apiClient.fetchSyncBatch(afterID: cursor, limit: Self.cursorBatchSize)
                retryAttempt = 0
                requestsDone += 1
                try await database.setSyncValue(String(batch.total), for: "total_remote_count")
                status.totalRemoteCount = batch.total

                let inserts = batch.listens.compactMap { $0.toInsert() }
                if !inserts.isEmpty {
                    try await database.upsertListens(inserts)
                    processedRows += inserts.count
                    rowsSinceRevision += inserts.count
                    status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
                }

                if let nextID = batch.nextAfterID, nextID > cursor {
                    cursor = nextID
                    try await database.setSyncValue(String(cursor), for: "last_remote_id")
                } else if let maxID = batch.listens.map(\.id).max(), maxID > cursor {
                    cursor = maxID
                    try await database.setSyncValue(String(cursor), for: "last_remote_id")
                }

                if rowsSinceRevision >= config.archiveRevisionStride {
                    rowsSinceRevision = 0
                    archiveRevision += 1
                }

                if !batch.hasMore || batch.listens.isEmpty {
                    try? await markBackfillComplete(total: batch.total)
                    if rowsSinceRevision > 0 {
                        archiveRevision += 1
                    }
                    break
                }

                if config.cursorBackfillDelay > .zero {
                    try? await Task.sleep(for: config.cursorBackfillDelay)
                }
            } catch RewindAPIError.rateLimited(let retryAfter) {
                retryAttempt += 1
                let delay = retryAfter ?? min(120, config.rateLimitBaseCooldown * pow(1.5, Double(retryAttempt - 1)))
                let until = Date.now.addingTimeInterval(delay)
                status.backfillPausedUntil = until
                try? await database.setSyncValue(String(until.timeIntervalSince1970), for: "backfill_retry_after")
                try? await Task.sleep(for: .seconds(delay))
                status.backfillPausedUntil = nil
                try? await database.setSyncValue(nil, for: "backfill_retry_after")
            } catch {
                // Stop quietly on transient offline errors; next foreground entry resumes right at `cursor`.
                break
            }
        }

        if rowsSinceRevision > 0 {
            archiveRevision += 1
        }
        return processedRows
    }

    private func backfillViaPublicRecent(username: String, maxRequests: Int?) async -> Int {
        var page = max(nextPublicRecentPage, 2)
        var anchorTotal = backfillAnchorTotal
        var requestsDone = 0
        var processedRows = 0
        var rowsSinceRevision = 0
        var retryAttempt = 0
        var adjustedForDrift = false

        while !Task.isCancelled {
            if let maxRequests, requestsDone >= maxRequests { break }

            // Drift adjustment on first request of a resumed session:
            // If new plays arrived on the server since we recorded `page`, shift forward accordingly
            // and overlap by 1 page on partial-page drift so zero listens are ever skipped.
            if !adjustedForDrift,
               let currentRemote = status.totalRemoteCount,
               anchorTotal > 0,
               currentRemote > anchorTotal
            {
                let drift = currentRemote - anchorTotal
                let driftPages = drift / Self.publicPageSize
                let overlap = (drift % Self.publicPageSize > 0) ? 1 : 0
                page = max(1, page + driftPages - overlap)
                anchorTotal = currentRemote
                adjustedForDrift = true
            }

            do {
                let response = try await apiClient.fetchRecent(
                    username: username,
                    page: page,
                    limit: Self.publicPageSize
                )
                retryAttempt = 0
                requestsDone += 1
                try await database.setSyncValue(String(response.total), for: "total_remote_count")
                status.totalRemoteCount = response.total

                // If remote total grew mid-run, compensate before advancing.
                if anchorTotal > 0 && response.total > anchorTotal {
                    let midDrift = response.total - anchorTotal
                    if midDrift >= Self.publicPageSize {
                        page += midDrift / Self.publicPageSize
                    }
                }
                anchorTotal = response.total
                backfillAnchorTotal = anchorTotal

                let inserts = response.listens.compactMap { $0.toInsert() }
                if inserts.isEmpty {
                    try? await markBackfillComplete(total: response.total)
                    break
                }

                try await database.upsertListens(inserts)
                processedRows += inserts.count
                rowsSinceRevision += inserts.count
                let localTotal = (try? await database.totalListenCount()) ?? status.syncedCount
                status.syncedCount = localTotal

                let reachedEnd = page * response.limit >= response.total
                if reachedEnd {
                    try? await markBackfillComplete(total: response.total)
                    break
                }

                page += 1
                nextPublicRecentPage = page
                try await database.setSyncValue(String(page), for: "backfill_next_page")
                try await database.setSyncValue(String(anchorTotal), for: "backfill_anchor_total")
                hasMoreRemoteHistory = localTotal < response.total

                if rowsSinceRevision >= config.archiveRevisionStride {
                    rowsSinceRevision = 0
                    archiveRevision += 1
                }

                if config.publicBackfillDelay > .zero {
                    try? await Task.sleep(for: config.publicBackfillDelay)
                }
            } catch RewindAPIError.rateLimited(let retryAfter) {
                retryAttempt += 1
                let delay = retryAfter ?? min(120, config.rateLimitBaseCooldown * pow(1.5, Double(retryAttempt - 1)))
                let until = Date.now.addingTimeInterval(delay)
                status.backfillPausedUntil = until
                try? await database.setSyncValue(String(until.timeIntervalSince1970), for: "backfill_retry_after")
                try? await Task.sleep(for: .seconds(delay))
                status.backfillPausedUntil = nil
                try? await database.setSyncValue(nil, for: "backfill_retry_after")
            } catch {
                // Network hiccup: preserve exact cursor (`backfill_next_page`) and resume cleanly next session.
                break
            }
        }

        if rowsSinceRevision > 0 {
            archiveRevision += 1
        }
        return processedRows
    }

    private func markBackfillComplete(total: Int) async throws {
        try await database.setSyncValue("1", for: "backfill_complete")
        try await database.setSyncValue(String(total), for: "total_remote_count")
        status.backfillComplete = true
        status.totalRemoteCount = total
        hasMoreRemoteHistory = false
        archiveRevision += 1
    }

    /// Loads the next page of historical scrobbles from Rewind on demand when the user scrolls
    /// past what has been backfilled so far in History.
    @discardableResult
    func loadMoreRemoteHistory(username: String) async -> Int {
        guard !username.isEmpty, hasMoreRemoteHistory, !status.usesSyncEndpoint else { return 0 }
        let pageToFetch = max(nextPublicRecentPage, 2)
        do {
            let response = try await apiClient.fetchRecent(
                username: username,
                page: pageToFetch,
                limit: Self.publicPageSize
            )
            let inserts = response.listens.compactMap { $0.toInsert() }
            if inserts.isEmpty {
                try? await markBackfillComplete(total: response.total)
                return 0
            }
            try await database.upsertListens(inserts)
            nextPublicRecentPage = pageToFetch + 1
            backfillAnchorTotal = response.total
            try await database.setSyncValue(String(nextPublicRecentPage), for: "backfill_next_page")
            try await database.setSyncValue(String(response.total), for: "backfill_anchor_total")
            try await database.setSyncValue(String(response.total), for: "total_remote_count")
            status.totalRemoteCount = response.total
            status.syncedCount = (try? await database.totalListenCount()) ?? status.syncedCount
            let reachedEnd = (pageToFetch * response.limit) >= response.total
            if reachedEnd {
                try? await markBackfillComplete(total: response.total)
            } else {
                hasMoreRemoteHistory = true
                archiveRevision += 1
            }
            return inserts.count
        } catch {
            return 0
        }
    }

    // MARK: - Unified On-Demand Fetch + Local SQLite Report Cache

    func cachedStats(range: StatsRange, limit: Int) async -> ListeningStats? {
        try? await database.loadCachedReport(ListeningStats.self, forKey: "stats:\(range.rawValue):\(limit)")
    }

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
