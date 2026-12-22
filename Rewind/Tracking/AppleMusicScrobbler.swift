import Foundation
import MediaPlayer
import MusicKit
import Observation

/// Pure, testable diff engine for Apple Music library snapshots and catalog recents.
enum AppleMusicDiffEngine {
    static let maxDeltaPerTrack = 10
    static let recentNewTrackWindowSeconds: TimeInterval = 86_400 // 24h

    struct LibraryItemInput: Sendable {
        let persistentID: String
        let artistName: String
        let trackName: String
        let releaseName: String?
        let durationMs: Int64?
        let playCount: Int
        let lastPlayedAt: Date?
    }

    /// Computes new listens by comparing current `MPMediaLibrary` counts against persisted snapshots.
    /// When `isBaselinePass` is true, returns zero listens so historical plays aren't re-scrobbled.
    static func diff(
        previous: [String: AppleMusicSnapshot],
        current: [LibraryItemInput],
        isBaselinePass: Bool,
        now: Date = .now
    ) -> (listens: [ListenInsert], updatedSnapshots: [AppleMusicSnapshot]) {
        var newListens: [ListenInsert] = []
        var updatedSnapshots: [AppleMusicSnapshot] = []

        for item in current {
            let artist = item.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
            let track = item.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !artist.isEmpty, !track.isEmpty else { continue }

            let nextSnap = AppleMusicSnapshot(
                persistentID: item.persistentID,
                artistName: artist,
                trackName: track,
                releaseName: item.releaseName?.trimmingCharacters(in: .whitespacesAndNewlines),
                playCount: item.playCount,
                lastPlayedAt: item.lastPlayedAt
            )

            let prev = previous[item.persistentID]
            let changed = prev == nil
                || prev?.playCount != item.playCount
                || prev?.lastPlayedAt != item.lastPlayedAt
            if changed {
                updatedSnapshots.append(nextSnap)
            }

            guard !isBaselinePass else { continue }

            let spacing = max(Double(item.durationMs ?? 180_000) / 1000.0, 180.0)

            if let prev {
                let delta = item.playCount - prev.playCount
                if delta > 0 {
                    let count = min(delta, maxDeltaPerTrack)
                    let anchor = item.lastPlayedAt ?? now
                    for idx in 0..<count {
                        let playedAt = anchor.addingTimeInterval(-Double(idx) * spacing)
                        newListens.append(ListenInsert(
                            remoteID: nil,
                            artistName: artist,
                            trackName: track,
                            releaseName: nextSnap.releaseName,
                            durationMs: item.durationMs,
                            isrc: nil,
                            externalID: "am:\(item.persistentID)",
                            source: "apple_music",
                            playedAt: playedAt,
                            artworkURL: nil
                        ))
                    }
                } else if let newDate = item.lastPlayedAt,
                          let oldDate = prev.lastPlayedAt,
                          newDate.timeIntervalSince(oldDate) >= 30
                {
                    // Handles edge cases where iCloud updates `lastPlayedDate` before incrementing `playCount`.
                    newListens.append(ListenInsert(
                        remoteID: nil,
                        artistName: artist,
                        trackName: track,
                        releaseName: nextSnap.releaseName,
                        durationMs: item.durationMs,
                        isrc: nil,
                        externalID: "am:\(item.persistentID)",
                        source: "apple_music",
                        playedAt: newDate,
                        artworkURL: nil
                    ))
                }
            } else if item.playCount > 0,
                      let lastPlayed = item.lastPlayedAt,
                      now.timeIntervalSince(lastPlayed) <= recentNewTrackWindowSeconds,
                      lastPlayed <= now.addingTimeInterval(300)
            {
                // Newly added track played within the last 24h.
                newListens.append(ListenInsert(
                    remoteID: nil,
                    artistName: artist,
                    trackName: track,
                    releaseName: nextSnap.releaseName,
                    durationMs: item.durationMs,
                    isrc: nil,
                    externalID: "am:\(item.persistentID)",
                    source: "apple_music",
                    playedAt: lastPlayed,
                    artworkURL: nil
                ))
            }
        }

        return (newListens, updatedSnapshots)
    }

    /// Generates a deterministic fingerprint for MusicKit `MusicRecentlyPlayedRequest` items.
    static func catalogFingerprint(id: String, artist: String, title: String) -> String {
        "\(id)|\(artist.lowercased())|\(title.lowercased())"
    }
}

/// Native on-device Apple Music scrobbler combining:
/// 1. `MPMediaLibrary` `playCount` / `lastPlayedDate` snapshot diffing (for in-library tracks).
/// 2. `MusicKit` `MusicRecentlyPlayedRequest<Track>` (for non-library Apple Music catalog streams).
/// 3. Foreground `MPMusicPlayerController.systemMusicPlayer` observation for live Now Playing.
@MainActor
@Observable
final class AppleMusicScrobbler {
    enum AuthState: String {
        case notDetermined = "Not requested"
        case authorized = "Authorized"
        case denied = "Denied"
        case restricted = "Restricted"
    }

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "rewind_apple_music_scrobble_enabled")
            if isEnabled {
                startObservingPlayback()
            } else {
                stopObservingPlayback()
                liveTrack = nil
            }
        }
    }

    private(set) var authState: AuthState = .notDetermined
    private(set) var liveTrack: NowPlayingTrack?
    private(set) var lastScanAt: Date?
    private(set) var lastQueuedCount: Int = 0
    private(set) var lastError: String?
    private(set) var isScanning: Bool = false

    private let database: RewindDatabase
    private var playbackObservers: [NSObjectProtocol] = []
    private var isGeneratingNotifications = false

    init(database: RewindDatabase) {
        self.database = database
        self.isEnabled = UserDefaults.standard.bool(forKey: "rewind_apple_music_scrobble_enabled")
        refreshAuthorizationStatus()
        if isEnabled {
            startObservingPlayback()
        }
    }

    func refreshAuthorizationStatus() {
        switch MusicAuthorization.currentStatus {
        case .authorized: authState = .authorized
        case .denied: authState = .denied
        case .restricted: authState = .restricted
        case .notDetermined: authState = .notDetermined
        @unknown default: authState = .notDetermined
        }
    }

    func requestAuthorization() async -> Bool {
        let musicStatus = await MusicAuthorization.request()
        let mediaStatus = await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        refreshAuthorizationStatus()
        let granted = (musicStatus == .authorized) || (mediaStatus == .authorized)
        if granted {
            authState = .authorized
            isEnabled = true
            await scanForNewPlays()
        }
        return granted
    }

    func startObservingPlayback() {
        guard !isGeneratingNotifications else { return }
        let player = MPMusicPlayerController.systemMusicPlayer
        player.beginGeneratingPlaybackNotifications()
        isGeneratingNotifications = true

        let center = NotificationCenter.default
        let itemObs = center.addObserver(
            forName: .MPMusicPlayerControllerNowPlayingItemDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLiveTrack()
                await self?.scanForNewPlays()
            }
        }
        let stateObs = center.addObserver(
            forName: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLiveTrack()
            }
        }
        playbackObservers = [itemObs, stateObs]
        refreshLiveTrack()
    }

    func stopObservingPlayback() {
        guard isGeneratingNotifications else { return }
        let player = MPMusicPlayerController.systemMusicPlayer
        player.endGeneratingPlaybackNotifications()
        isGeneratingNotifications = false
        for obs in playbackObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        playbackObservers.removeAll()
    }

    func refreshLiveTrack() {
        guard isEnabled, authState == .authorized else {
            liveTrack = nil
            return
        }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard player.playbackState == .playing, let item = player.nowPlayingItem else {
            liveTrack = nil
            return
        }
        let artist = item.artist ?? item.albumArtist ?? ""
        let title = item.title ?? ""
        guard !artist.isEmpty, !title.isEmpty else {
            liveTrack = nil
            return
        }
        let durationMs = item.playbackDuration > 0 ? Int64(item.playbackDuration * 1000) : nil
        let progressMs = player.currentPlaybackTime >= 0 ? Int64(player.currentPlaybackTime * 1000) : nil

        liveTrack = NowPlayingTrack(
            artistName: artist,
            trackName: title,
            releaseName: item.albumTitle,
            durationMs: durationMs,
            progressMs: progressMs,
            source: "apple_music",
            artworkURL: nil,
            startedAt: Date().addingTimeInterval(-player.currentPlaybackTime),
            expiresAt: nil,
            isPaused: false,
            origin: .appleMusicLocal
        )
    }

    /// Minimum interval between automatic full `MPMediaLibrary` scans to avoid redundant scanning on rapid skips/refreshes.
    private static let minAutoScanInterval: TimeInterval = 30

    /// Scans both `MPMediaLibrary` play counts and MusicKit recently played catalog tracks.
    /// Returns the number of newly queued scrobbles.
    @discardableResult
    func scanForNewPlays(force: Bool = false) async -> Int {
        guard isEnabled, authState == .authorized, !isScanning else { return 0 }
        if !force, let lastScanAt, Date.now.timeIntervalSince(lastScanAt) < Self.minAutoScanInterval {
            return 0
        }
        isScanning = true
        lastError = nil
        defer { isScanning = false }

        var queuedTotal = 0

        // 1. Library playCount / lastPlayedDate snapshot diff (off main thread).
        do {
            let baselineDone = (try? await database.syncValue(for: "apple_music_baseline_done")) == "1"
            let previous = try await database.loadAppleMusicSnapshots()
            let currentItems = await Task.detached(priority: .utility) {
                Self.readMediaLibraryItems()
            }.value

            let result = AppleMusicDiffEngine.diff(
                previous: previous,
                current: currentItems,
                isBaselinePass: !baselineDone
            )

            if !result.updatedSnapshots.isEmpty {
                try await database.saveAppleMusicSnapshots(result.updatedSnapshots)
            }
            if !baselineDone {
                try await database.setSyncValue("1", for: "apple_music_baseline_done")
            }

            for listen in result.listens {
                if try await database.enqueueScrobble(listen) {
                    queuedTotal += 1
                }
            }
        } catch {
            lastError = error.localizedDescription
        }

        // 2. MusicKit `MusicRecentlyPlayedRequest<Track>` (catches non-library catalog streams).
        if MusicAuthorization.currentStatus == .authorized {
            do {
                let catalogBaselineDone = (try? await database.syncValue(for: "apple_music_catalog_baseline_done")) == "1"
                var request = MusicRecentlyPlayedRequest<Track>()
                request.limit = 25
                let response = try await request.response()
                let now = Date()

                for (index, track) in response.items.enumerated() {
                    let fingerprint = AppleMusicDiffEngine.catalogFingerprint(
                        id: track.id.rawValue,
                        artist: track.artistName,
                        title: track.title
                    )
                    let alreadySeen = try await database.hasSeenCatalogFingerprint(fingerprint)
                    if !alreadySeen {
                        try await database.markCatalogFingerprintSeen(fingerprint, at: now)
                        if catalogBaselineDone {
                            let durationMs = track.duration.map { Int64($0 * 1000) }
                            let approxPlayedAt = now.addingTimeInterval(-Double(index) * max(track.duration ?? 210, 180))
                            let artworkURL = track.artwork?.url(width: 600, height: 600)?.absoluteString
                            let insert = ListenInsert(
                                remoteID: nil,
                                artistName: track.artistName,
                                trackName: track.title,
                                releaseName: track.albumTitle,
                                durationMs: durationMs,
                                isrc: track.isrc,
                                externalID: "am_cat:\(track.id.rawValue)",
                                source: "apple_music",
                                playedAt: approxPlayedAt,
                                artworkURL: artworkURL
                            )
                            if try await database.enqueueScrobble(insert) {
                                queuedTotal += 1
                            }
                        }
                    }
                }

                if !catalogBaselineDone {
                    try await database.setSyncValue("1", for: "apple_music_catalog_baseline_done")
                }
            } catch {
                // MusicKit recently played fails on Simulator without an Apple Music subscription;
                // preserve any error softly without blocking library browsing.
                #if !targetEnvironment(simulator)
                lastError = error.localizedDescription
                #endif
            }
        }

        lastScanAt = .now
        lastQueuedCount = queuedTotal
        return queuedTotal
    }

    private nonisolated static func readMediaLibraryItems() -> [AppleMusicDiffEngine.LibraryItemInput] {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return [] }
        let query = MPMediaQuery.songs()
        guard let items = query.items else { return [] }
        var results: [AppleMusicDiffEngine.LibraryItemInput] = []
        results.reserveCapacity(items.count)
        for item in items {
            let playCount = item.playCount
            guard playCount > 0 || item.lastPlayedDate != nil else { continue }
            guard let artist = item.artist ?? item.albumArtist, let title = item.title else { continue }
            results.append(AppleMusicDiffEngine.LibraryItemInput(
                persistentID: String(item.persistentID),
                artistName: artist,
                trackName: title,
                releaseName: item.albumTitle,
                durationMs: item.playbackDuration > 0 ? Int64(item.playbackDuration * 1000) : nil,
                playCount: playCount,
                lastPlayedAt: item.lastPlayedDate
            ))
        }
        return results
    }
}
