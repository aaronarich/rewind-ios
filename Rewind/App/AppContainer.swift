import Foundation
import Observation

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
    /// Held here so a transfer keeps running when its screen is closed.
    let libraryTransfer: AppleMusicTransfer
    let libraryExport: AppleMusicExport
    /// True when the transfer screens run on canned data, for UI tests.
    let usesDemoTransfer: Bool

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

    /// A transfer needs a real server and a token for it.
    var canTransfer: Bool {
        usesDemoTransfer || (!isDemoMode && hasAPIToken)
    }

    var validServerURL: URL? {
        let trimmed = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        return URL(string: normalized)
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
        var server: any TransferServer = client
        var music = AppleMusicAPI(http: MusicKitAppleMusic())
        var progressStore = TransferProgressStore()
        var demoTransfer = false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(DemoTransferServer.launchArgument) {
            demoTransfer = true
            server = DemoTransferServer()
            music = AppleMusicAPI(http: DemoAppleMusic())
            progressStore = TransferProgressStore(url: URL.temporaryDirectory.appending(path: "demo-\(UUID()).json"))
        }
        #endif
        self.usesDemoTransfer = demoTransfer
        self.libraryTransfer = AppleMusicTransfer(
            server: server, music: music, store: progressStore, onWorkingChange: { KeepAwake.set($0) }
        )
        self.libraryExport = AppleMusicExport(server: server, music: music, onWorkingChange: { KeepAwake.set($0) })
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
        try? await database.clearLibrary()
        try? await database.seedDemoLibrary()
        isDemoMode = true
        username = "demo"
        await syncEngine.refreshLocalCounters()
        syncEngine.markLibraryUpdated()
    }

    func signOut() async {
        nowPlaying.stopPolling()
        libraryTransfer.reset()
        libraryExport.reset()
        spotifyTracker.disconnect(clearCredentials: true)
        keychain.delete(.rewindAPIToken)
        try? await database.clearLibrary()
        isDemoMode = false
        username = ""
        await syncEngine.refreshLocalCounters()
    }

    func syncNow(fullResync: Bool = false) async {
        guard !isDemoMode, !username.isEmpty else {
            await syncEngine.refreshLocalCounters()
            return
        }
        if appleMusicScrobbler.isEnabled {
            _ = await appleMusicScrobbler.scanForNewPlays()
        }
        await syncEngine.sync(username: username, hasAPIToken: hasAPIToken, fullResync: fullResync)
    }

    func handleForegroundEntry() async {
        await syncEngine.refreshLocalCounters()
        guard isConfigured, !isDemoMode else { return }
        spotifyTracker.handleSceneBecameActive()
        nowPlaying.startForegroundPolling(username: username, hasAPIToken: hasAPIToken)
        await syncNow(fullResync: false)
    }

    func handleBackgroundEntry() {
        nowPlaying.stopPolling()
        spotifyTracker.handleSceneLeftForeground()
    }

    func deleteListen(_ listen: Listen) async {
        try? await database.deleteListen(localID: listen.localID)
        if !isDemoMode, hasAPIToken, let remoteID = listen.remoteID {
            try? await apiClient.deleteRemoteListen(id: remoteID)
        }
        await syncEngine.refreshLocalCounters()
    }
}
