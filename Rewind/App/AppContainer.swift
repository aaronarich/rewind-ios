import Foundation
import Observation
import SwiftUI
import UIKit

/// Central observable dependency container injected into the SwiftUI environment.
@MainActor
@Observable
final class AppContainer {
    static let defaultServerURL = "https://rewind.aarich.dev"

    let database: RewindDatabase
    let keychain: KeychainStore
    let artworkCache: ArtworkCache
    let apiClient: RewindAPIClient
    let syncEngine: SyncEngine
    let appleMusicScrobbler: AppleMusicScrobbler
    let spotifyTracker: SpotifyRemoteTracker
    let nowPlaying: NowPlayingCoordinator
    let whimsy = Whimsy()

    private var foregroundSyncLoop: Task<Void, Never>?
    private var pendingTrackSyncTask: Task<Void, Never>?
    private var lastForegroundEntryAt: Date = .distantPast

    var serverURLString: String {
        didSet { UserDefaults.standard.set(serverURLString, forKey: "rewind_server_url") }
    }

    var username: String {
        didSet { UserDefaults.standard.set(username, forKey: "rewind_username") }
    }

    var isDemoMode: Bool {
        didSet { UserDefaults.standard.set(isDemoMode, forKey: "rewind_demo_mode") }
    }

    var appearance: RewindAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "rewind_appearance") }
    }

    var bayerDitherEnabled: Bool {
        didSet { UserDefaults.standard.set(bayerDitherEnabled, forKey: "rewind_bayer_dither_enabled") }
    }

    var isConfigured: Bool {
        isDemoMode || (!username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && validServerURL != nil)
    }

    var hasAPIToken: Bool {
        !(keychain.get(.rewindAPIToken) ?? "").isEmpty
    }

    var validServerURL: URL? {
        let trimmed = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        return URL(string: normalized)
    }

    // MARK: - Covers

    /// What to load for a cover, or nil when there isn't one. Thumbnails use Spotify's 300px rendition, and
    /// everything is downsampled to what is drawn.
    func coverRequest(_ raw: String?, pixels: Int, isLarge: Bool = false) -> CoverRequest? {
        guard let raw, let url = Self.absoluteArtworkURL(raw, server: validServerURL) else { return nil }
        let isThumbnail = pixels <= 64
        return CoverRequest(
            url: isThumbnail ? RewindFormat.spotifyThumbnailURL(url) : url,
            pixels: pixels,
            maxPixelSize: isThumbnail ? 300 : (isLarge ? 1280 : 640),
            palette: whimsy.palette
        )
    }

    /// Covers the server found itself come back as paths on it (`/storage/artwork/…`).
    static func absoluteArtworkURL(_ raw: String, server: URL?) -> String? {
        guard !raw.isEmpty else { return nil }
        return raw.hasPrefix("/") ? URL(string: raw, relativeTo: server)?.absoluteString : raw
    }

    /// The finest dither of a cover already in memory, to stand in for the original while it loads.
    func largestCachedDither(of raw: String) -> UIImage? {
        [(112, true), (112, false), (56, false), (32, false)].lazy
            .compactMap { self.coverRequest(raw, pixels: $0.0, isLarge: $0.1) }
            .compactMap { self.artworkCache.cachedDither(for: $0) }
            .first
    }

    // MARK: - Theme

    /// Switches theme. When that changes what is on screen, the new paper spreads across it from `point` first.
    func changeAppearance(to next: RewindAppearance, from point: CGPoint) {
        whimsy.field.finishFlood()
        // The scene's own traits follow the theme forced on it; only the screen still knows the system's.
        let system = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.traitCollection.userInterfaceStyle }
            .first ?? .light
        func isDark(_ appearance: RewindAppearance) -> Bool {
            (appearance.colorScheme ?? (system == .dark ? .dark : .light)) == .dark
        }
        let isSpreading = whimsy.isPlayful && isDark(next) != isDark(appearance) && whimsy.field.flood(
            from: point,
            colour: RewindColor.paperHex(dark: isDark(next)),
            whenCovered: { [weak self] in self?.appearance = next }
        )
        if !isSpreading {
            appearance = next
        }
    }

    init() {
        let dbPath = RewindDatabase.defaultDatabaseURL().path
        let db: RewindDatabase
        do {
            db = try RewindDatabase(path: dbPath)
        } catch {
            // Fallback to in-memory DB if disk cannot be opened (should never happen in practice).
            db = try! RewindDatabase(path: ":memory:")
        }
        self.database = db
        self.keychain = KeychainStore()
        self.artworkCache = ArtworkCache()

        let savedURL = UserDefaults.standard.string(forKey: "rewind_server_url") ?? Self.defaultServerURL
        let savedUser = UserDefaults.standard.string(forKey: "rewind_username") ?? ""
        let savedDemo = UserDefaults.standard.bool(forKey: "rewind_demo_mode")
        let savedAppearance = UserDefaults.standard.string(forKey: "rewind_appearance")
            .flatMap(RewindAppearance.init(rawValue:)) ?? .system
        let savedDither = UserDefaults.standard.object(forKey: "rewind_bayer_dither_enabled") as? Bool ?? true

        self.serverURLString = savedURL
        self.username = savedUser
        self.isDemoMode = savedDemo
        self.appearance = savedAppearance
        self.bayerDitherEnabled = savedDither

        let initialURL = URL(string: savedURL) ?? URL(string: Self.defaultServerURL)!
        let token = keychain.get(.rewindAPIToken)
        let client = RewindAPIClient(baseURL: initialURL, apiToken: token)
        self.apiClient = client
        self.syncEngine = SyncEngine(database: db, apiClient: client)

        let apple = AppleMusicScrobbler(database: db)
        let spotify = SpotifyRemoteTracker(keychain: keychain)
        self.appleMusicScrobbler = apple
        self.spotifyTracker = spotify
        self.nowPlaying = NowPlayingCoordinator(
            apiClient: client,
            appleMusic: apple,
            spotifyRemote: spotify
        )
        self.nowPlaying.onTrackTransition = { [weak self] in
            self?.scheduleTrackTransitionSync()
        }
    }

    func connectAccount(serverURL: String, username: String, apiToken: String?) async throws {
        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmedURL.contains("://") ? trimmedURL : "https://\(trimmedURL)"
        guard let url = URL(string: normalized) else {
            throw RewindAPIError.invalidBaseURL
        }

        let trimmedToken = apiToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))

        await apiClient.configure(baseURL: url, apiToken: trimmedToken)

        // If a ListenBrainz token was supplied, validate it live and auto-fill the username!
        if let trimmedToken, !trimmedToken.isEmpty {
            let validation = try await apiClient.validateToken(trimmedToken)
            guard validation.valid else {
                throw RewindAPIError.unauthorized
            }
            if resolvedUsername.isEmpty, let fromToken = validation.userName {
                resolvedUsername = fromToken
            }
            keychain.set(trimmedToken, for: .rewindAPIToken)
        } else {
            keychain.delete(.rewindAPIToken)
        }

        guard !resolvedUsername.isEmpty else {
            throw RewindAPIError.notFound
        }

        // Verify connectivity via `/api/version` or public recent when no token.
        if trimmedToken == nil || trimmedToken?.isEmpty == true {
            _ = try await apiClient.fetchRecent(username: resolvedUsername, page: 1, limit: 1)
        }

        let switchedAccount = (self.username.lowercased() != resolvedUsername.lowercased())
            || (self.serverURLString != normalized)
            || self.isDemoMode

        self.isDemoMode = false
        self.serverURLString = normalized
        self.username = resolvedUsername

        if switchedAccount {
            try? await database.clearLibrary()
            syncEngine.markLibraryUpdated()
        }

        nowPlaying.startForegroundPolling(username: resolvedUsername, hasAPIToken: hasAPIToken)
        Task {
            await self.syncNow(fullResync: switchedAccount)
        }
    }

    func enterDemoMode() async {
        syncEngine.cancelBackgroundBackfill()
        stopForegroundSyncLoop()
        try? await database.clearLibrary()
        try? await database.seedDemoLibrary()
        isDemoMode = true
        username = "demo"
        await syncEngine.refreshLocalCounters()
        syncEngine.markLibraryUpdated()
    }

    func signOut() async {
        syncEngine.cancelBackgroundBackfill()
        stopForegroundSyncLoop()
        nowPlaying.stopPolling()
        spotifyTracker.disconnect(clearCredentials: true)
        keychain.delete(.rewindAPIToken)
        try? await database.clearLibrary()
        isDemoMode = false
        username = ""
        await syncEngine.refreshLocalCounters()
    }

    func syncNow(fullResync: Bool = false, wipeLocalFirst: Bool = false) async {
        guard !isDemoMode, !username.isEmpty else {
            await syncEngine.refreshLocalCounters()
            return
        }
        if appleMusicScrobbler.isEnabled {
            _ = await appleMusicScrobbler.scanForNewPlays(force: fullResync)
        }
        await syncEngine.sync(
            username: username,
            hasAPIToken: hasAPIToken,
            fullResync: fullResync,
            wipeLocalFirst: wipeLocalFirst
        )
        if syncEngine.status.lastError == nil,
           let total = syncEngine.status.totalRemoteCount,
           UIApplication.shared.applicationState != .background
        {
            whimsy.noteLifetimePlays(total, account: "\(username.lowercased())@\(validServerURL?.host() ?? "")")
        }
    }

    func handleForegroundEntry() async {
        // Deduplicate cold-launch `.task` and `.onChange(of: scenePhase)` firing back-to-back.
        guard Date.now.timeIntervalSince(lastForegroundEntryAt) > 1.5 else { return }
        lastForegroundEntryAt = .now

        await syncEngine.refreshLocalCounters()
        guard isConfigured, !isDemoMode else { return }
        spotifyTracker.handleSceneBecameActive()
        nowPlaying.startForegroundPolling(username: username, hasAPIToken: hasAPIToken)
        startForegroundSyncLoop()
        await syncNow(fullResync: false)
        Task.detached(priority: .utility) { [artworkCache] in
            await artworkCache.pruneDiskCacheIfNeeded()
        }
    }

    func handleBackgroundEntry() {
        stopForegroundSyncLoop()
        pendingTrackSyncTask?.cancel()
        pendingTrackSyncTask = nil
        syncEngine.cancelBackgroundBackfill()
        nowPlaying.stopPolling()
        spotifyTracker.handleSceneLeftForeground()
    }

    /// Runs a bounded sync + backfill chunk inside iOS background refresh/processing tasks.
    func runBackgroundSync(maxBackfillRequests: Int) async {
        guard isConfigured, !isDemoMode, !username.isEmpty else { return }
        if appleMusicScrobbler.isEnabled {
            _ = await appleMusicScrobbler.scanForNewPlays()
        }
        await syncEngine.sync(
            username: username,
            hasAPIToken: hasAPIToken,
            fullResync: false,
            autoBackfill: false
        )
        _ = await syncEngine.runIncrementalBackfillBatch(
            username: username,
            hasAPIToken: hasAPIToken,
            maxRequests: maxBackfillRequests,
            respectRateLimitWait: false
        )
    }

    private func startForegroundSyncLoop() {
        stopForegroundSyncLoop()
        foregroundSyncLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5 * 60))
                guard !Task.isCancelled, let self, self.isConfigured, !self.isDemoMode else { return }
                await self.syncNow(fullResync: false)
            }
        }
    }

    private func stopForegroundSyncLoop() {
        foregroundSyncLoop?.cancel()
        foregroundSyncLoop = nil
    }

    /// Waits briefly after a track changes so Rewind's server poller records the finished listen,
    /// then pulls it cleanly into the local SQLite mirror.
    private func scheduleTrackTransitionSync() {
        pendingTrackSyncTask?.cancel()
        pendingTrackSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, let self, self.isConfigured, !self.isDemoMode else { return }
            await self.syncNow(fullResync: false)
        }
    }

    func deleteListen(_ listen: Listen) async {
        try? await database.deleteListen(localID: listen.localID)
        if !isDemoMode, hasAPIToken, let remoteID = listen.remoteID {
            try? await apiClient.deleteRemoteListen(id: remoteID)
        }
        await syncEngine.refreshLocalCounters()
    }
}
