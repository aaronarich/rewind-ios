import Foundation
import Observation

/// Matches the server's Spotify snapshot against the Apple Music catalog, then adds it.
/// Nothing is written to Apple Music until `add()`.
@MainActor
@Observable
final class AppleMusicTransfer {
    enum Phase: Equatable {
        case idle
        case working(label: String, done: Int, total: Int)
        case matched
        case finished
    }

    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?
    private(set) var songCount = 0
    private(set) var albumCount = 0
    private(set) var artistCount = 0
    private(set) var playlists: [TransferPlaylist] = []
    private(set) var missing: [TransferItem] = []
    private(set) var failedCount = 0

    private let server: any TransferServer
    private let music: AppleMusicAPI
    private let store: TransferProgressStore
    private let onWorkingChange: @MainActor (Bool) -> Void
    private var items: [TransferItem] = []
    private var progress: TransferProgress
    private var task: Task<Void, Never>?
    private var consecutiveFailures = 0

    var isWorking: Bool { task != nil }

    init(
        server: any TransferServer,
        music: AppleMusicAPI,
        store: TransferProgressStore = TransferProgressStore(),
        onWorkingChange: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.server = server
        self.music = music
        self.store = store
        self.onWorkingChange = onWorkingChange
        self.progress = store.load()
    }

    func match() {
        run { try await $0.loadAndMatch() }
    }

    func add() {
        run { try await $0.addToAppleMusic() }
    }

    func stop() {
        task?.cancel()
    }

    /// Returns once the current step is over, so tests can look at the result.
    func wait() async {
        await task?.value
    }

    /// Forgets the loaded snapshot, for signing out. Saved progress stays.
    func reset() {
        task?.cancel()
        items = []
        playlists = []
        missing = []
        phase = .idle
        errorMessage = nil
    }

    private func run(_ work: @escaping @MainActor (AppleMusicTransfer) async throws -> Void) {
        guard task == nil else { return }
        errorMessage = nil
        onWorkingChange(true)
        task = Task {
            do {
                try await work(self)
            } catch is CancellationError {
                self.phase = self.items.isEmpty ? .idle : .matched
            } catch {
                self.errorMessage = error.localizedDescription
                self.phase = self.items.isEmpty ? .idle : .matched
            }
            self.onWorkingChange(false)
            self.task = nil
        }
    }

    private func ensureReady() async throws {
        switch await music.readiness() {
        case .ready: return
        case .notAuthorized: throw TransferError.notAuthorized
        case .noSyncLibrary: throw TransferError.noSyncLibrary
        }
    }

    // MARK: - Match

    private func loadAndMatch() async throws {
        phase = .working(label: "Loading your snapshot", done: 0, total: 0)
        try await ensureReady()
        let snapshot: TransferSnapshotResponse
        do {
            snapshot = try await server.fetchTransferSnapshot()
        } catch RewindAPIError.notFound {
            throw TransferError.noSnapshot
        }

        var loaded: [TransferItem] = []
        var afterID: Int64 = 0
        var hasMore = true
        while hasMore {
            try Task.checkCancellation()
            let page = try await server.fetchTransferItems(afterID: afterID)
            loaded += page.items
            afterID = page.nextAfterID
            hasMore = page.hasMore
        }

        // Retry earlier misses: Apple's catalog changes.
        progress.matches = progress.matches.filter { !$0.value.isEmpty }

        var seen = Set<String>()
        let unmatched = loaded.filter { progress.matches[$0.matchKey] == nil && seen.insert($0.matchKey).inserted }
        let total = unmatched.count
        var done = 0
        let storefront = try await music.storefront()

        // Recording codes (ISRC) are exact, and the catalog takes 25 at a time.
        let coded = unmatched.filter { $0.isSong && $0.isrc?.isEmpty == false }
        for batch in coded.chunked(25) {
            phase = .working(label: "Matching songs", done: done, total: total)
            let codes = batch.compactMap { $0.isrc?.uppercased() }
            let found = try await music.songs(isrcs: codes, storefront: storefront)
            for item in batch {
                let candidates = found.filter { $0.attributes?.isrc?.uppercased() == item.isrc?.uppercased() }
                // Prefer the pressing from the same album.
                let best = candidates.first {
                    TransferText.normalized($0.attributes?.albumName ?? "")
                        == TransferText.normalized(item.albumName ?? "")
                } ?? candidates.first
                if let best {
                    progress.matches[item.matchKey] = best.id
                    done += 1
                }
            }
            try store.save(progress)
        }

        for item in unmatched where progress.matches[item.matchKey] == nil {
            let label = item.isAlbum ? "Matching albums" : item.isArtist ? "Matching artists" : "Searching by name"
            phase = .working(label: label, done: done, total: total)
            progress.matches[item.matchKey] = try await search(item, storefront: storefront) ?? ""
            done += 1
            if done.isMultiple(of: 10) {
                try store.save(progress)
            }
        }
        try store.save(progress)

        items = loaded
        playlists = snapshot.playlists
        songCount = Set(loaded.filter(\.isSong).map(\.matchKey)).count
        albumCount = loaded.filter(\.isAlbum).count
        artistCount = loaded.filter(\.isArtist).count
        var listed = Set<String>()
        missing = loaded.filter {
            progress.matches[$0.matchKey] == "" && listed.insert($0.matchKey).inserted
        }
        phase = .matched
    }

    private func search(_ item: TransferItem, storefront: String) async throws -> String? {
        if item.isArtist {
            let found = try await music.search(item.name, type: "artists", storefront: storefront)
            return found.first { TransferText.normalized($0.name) == TransferText.normalized(item.name) }?.id
        }
        let artist = item.artistName ?? ""
        let term = "\(TransferText.normalized(item.name)) \(artist)"
        let found = try await music.search(term, type: item.isAlbum ? "albums" : "songs", storefront: storefront)
        return found.first {
            TransferText.matches(
                title: $0.name, artist: $0.attributes?.artistName ?? "",
                wantedTitle: item.name, wantedArtist: artist
            )
        }?.id
    }

    // MARK: - Add

    private func addToAppleMusic() async throws {
        try await ensureReady()
        failedCount = 0
        consecutiveFailures = 0

        let songs = pending(kind: TransferKind.savedTrack, done: progress.addedToLibrary)
        let albums = pending(kind: TransferKind.savedAlbum, done: progress.addedToLibrary)
        let artists = pending(kind: TransferKind.followedArtist, done: progress.favoritedArtists)
        let readable = playlists.filter(\.readable)
        let total = songs.count + albums.count + artists.count + readable.count
        var done = 0

        for batch in songs.chunked(25) {
            phase = .working(label: "Adding saved songs", done: done, total: total)
            if try await attempt(batch.count, { try await music.addToLibrary(songIDs: batch) }) {
                progress.addedToLibrary.formUnion(batch)
                try store.save(progress)
            }
            done += batch.count
        }

        for batch in albums.chunked(25) {
            phase = .working(label: "Adding albums", done: done, total: total)
            if try await attempt(batch.count, { try await music.addToLibrary(albumIDs: batch) }) {
                progress.addedToLibrary.formUnion(batch)
                try store.save(progress)
            }
            done += batch.count
        }

        for batch in artists.chunked(25) {
            phase = .working(label: "Adding favorite artists", done: done, total: total)
            if try await attempt(batch.count, { try await music.favorite(artistIDs: batch) }) {
                progress.favoritedArtists.formUnion(batch)
                try store.save(progress)
            }
            done += batch.count
        }

        for playlist in readable {
            phase = .working(label: "Building \(playlist.name)", done: done, total: total)
            try await build(playlist)
            done += 1
        }

        phase = .finished
    }

    /// Matched IDs not dealt with yet. Spotify lists the newest first; adding oldest first keeps
    /// Apple's "Recently Added" reading the same.
    private func pending(kind: String, done: Set<String>) -> [String] {
        var seen = Set<String>()
        return items.filter { $0.kind == kind }
            .sorted { $0.position > $1.position }
            .compactMap { progress.matches[$0.matchKey] }
            .filter { !$0.isEmpty && !done.contains($0) && seen.insert($0).inserted }
    }

    private func build(_ playlist: TransferPlaylist) async throws {
        let wanted = items
            .filter { $0.playlistID == playlist.id && $0.isSong }
            .sorted { $0.position < $1.position }
            .compactMap { progress.matches[$0.matchKey] }
            .filter { !$0.isEmpty }
        guard !wanted.isEmpty else { return }

        var state = progress.playlists[playlist.externalID]
        if let known = state, try await !music.playlistExists(known.appleID) {
            // Deleted in Apple Music since the last run.
            state = nil
        }
        if state == nil {
            var id = ""
            let created = try await attempt(wanted.count) {
                id = try await music.createPlaylist(name: playlist.name, description: playlist.description)
            }
            guard created else { return }
            state = TransferProgress.PlaylistState(appleID: id)
            progress.playlists[playlist.externalID] = state
            try store.save(progress)
        }
        guard var state else { return }

        let remaining = TransferProgress.remaining(wanted: wanted, added: state.addedSongIDs)
        for batch in remaining.chunked(25) {
            guard try await attempt(batch.count, { try await music.addTracks(batch, toPlaylist: state.appleID) })
            else {
                // Carrying on would put the later songs ahead of these.
                return
            }
            state.addedSongIDs += batch
            progress.playlists[playlist.externalID] = state
            try store.save(progress)
        }
    }

    /// One bad batch is counted and skipped; a run of failures means something is wrong, so stop.
    private func attempt(_ count: Int, _ work: () async throws -> Void) async throws -> Bool {
        try Task.checkCancellation()
        do {
            try await work()
        } catch let error as AppleMusicError where !error.stopsEverything {
            failedCount += count
            consecutiveFailures += 1
            if consecutiveFailures >= 3 {
                throw error
            }
            return false
        }
        consecutiveFailures = 0
        return true
    }
}

enum TransferError: LocalizedError {
    case notAuthorized
    case noSyncLibrary
    case noSnapshot

    static let serverTooOld = "Your Rewind server needs updating before it can take an Apple Music library."
    static let serverBusy = "Rewind is still adding your last upload to Spotify. Send again when it has finished."

    var errorDescription: String? {
        switch self {
        case .notAuthorized: "Allow Rewind to use Apple Music in the Settings app, then try again."
        case .noSyncLibrary:
            "Apple Music needs a subscription with Sync Library turned on (Settings, then Apps, then Music)."
        case .noSnapshot: "No snapshot yet. On your Rewind website, open Settings and choose Move your library."
        }
    }
}
