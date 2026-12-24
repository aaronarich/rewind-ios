import Foundation
import MusicKit
import Observation
import UIKit

/// Matches the server's library snapshot against the Apple Music catalog, then adds it.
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

    private let apiClient: RewindAPIClient
    private let store: TransferProgressStore
    private var items: [TransferItem] = []
    private var progress: TransferProgress
    private var task: Task<Void, Never>?
    private var consecutiveFailures = 0

    var isWorking: Bool { task != nil }

    init(apiClient: RewindAPIClient, store: TransferProgressStore = TransferProgressStore()) {
        self.apiClient = apiClient
        self.store = store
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
        // iOS suspends the app when the screen locks, so keep it awake while working.
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            do {
                try await work(self)
            } catch is CancellationError {
                self.phase = self.items.isEmpty ? .idle : .matched
            } catch {
                self.errorMessage = error.localizedDescription
                self.phase = self.items.isEmpty ? .idle : .matched
            }
            UIApplication.shared.isIdleTimerDisabled = false
            self.task = nil
        }
    }

    // MARK: - Match

    private func loadAndMatch() async throws {
        guard await MusicAuthorization.request() == .authorized else {
            throw TransferError.notAuthorized
        }
        phase = .working(label: "Loading your snapshot", done: 0, total: 0)
        let snapshot: TransferSnapshotResponse
        do {
            snapshot = try await apiClient.fetchTransferSnapshot()
        } catch RewindAPIError.notFound {
            throw TransferError.noSnapshot
        }

        var loaded: [TransferItem] = []
        var afterID: Int64 = 0
        var hasMore = true
        while hasMore {
            try Task.checkCancellation()
            let page = try await apiClient.fetchTransferItems(afterID: afterID)
            loaded += page.items
            afterID = page.nextAfterID
            hasMore = page.hasMore
        }

        // Retry earlier misses: Apple's catalog changes.
        progress.matches = progress.matches.filter { !$0.value.isEmpty }

        var seen = Set<String>()
        let unmatched = loaded.filter {
            ($0.isSong || $0.isAlbum) && progress.matches[$0.matchKey] == nil && seen.insert($0.matchKey).inserted
        }
        let songs = unmatched.filter(\.isSong)
        let total = unmatched.count
        var done = 0

        // Recording codes (ISRC) are exact, and the catalog takes 25 at a time.
        let coded = songs.filter { $0.isrc?.isEmpty == false }
        for batch in coded.chunked(25) {
            try Task.checkCancellation()
            phase = .working(label: "Matching songs", done: done, total: total)
            let codes = batch.compactMap { $0.isrc?.uppercased() }
            let request = MusicCatalogResourceRequest<Song>(matching: \.isrc, memberOf: codes)
            let found = try await request.response().items
            for item in batch {
                let candidates = found.filter { $0.isrc?.uppercased() == item.isrc?.uppercased() }
                // Prefer the pressing from the same album.
                let best = candidates.first {
                    TransferText.normalized($0.albumTitle ?? "") == TransferText.normalized(item.albumName ?? "")
                } ?? candidates.first
                if let best {
                    progress.matches[item.matchKey] = best.id.rawValue
                    done += 1
                }
            }
            try store.save(progress)
        }

        for item in unmatched where progress.matches[item.matchKey] == nil {
            try Task.checkCancellation()
            phase = .working(label: item.isAlbum ? "Matching albums" : "Searching by name", done: done, total: total)
            progress.matches[item.matchKey] = try await search(item) ?? ""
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
        artistCount = loaded.filter { $0.kind == "followed_artist" }.count
        var listed = Set<String>()
        missing = loaded.filter {
            progress.matches[$0.matchKey] == "" && listed.insert($0.matchKey).inserted
        }
        phase = .matched
    }

    private func search(_ item: TransferItem) async throws -> String? {
        let artist = item.artistName ?? ""
        let term = "\(TransferText.normalized(item.name)) \(artist)"
        if item.isAlbum {
            var request = MusicCatalogSearchRequest(term: term, types: [Album.self])
            request.limit = 10
            return try await request.response().albums.first {
                TransferText.matches(title: $0.title, artist: $0.artistName, wantedTitle: item.name, wantedArtist: artist)
            }?.id.rawValue
        }
        var request = MusicCatalogSearchRequest(term: term, types: [Song.self])
        request.limit = 10
        return try await request.response().songs.first {
            TransferText.matches(title: $0.title, artist: $0.artistName, wantedTitle: item.name, wantedArtist: artist)
        }?.id.rawValue
    }

    // MARK: - Add

    private func addToAppleMusic() async throws {
        failedCount = 0
        consecutiveFailures = 0

        let savedSongs = pendingLibraryIDs(kind: "saved_track")
        let savedAlbums = pendingLibraryIDs(kind: "saved_album")
        let readable = playlists.filter(\.readable)
        let total = savedSongs.count + savedAlbums.count + readable.count
        var done = 0

        for batch in savedSongs.chunked(25) {
            let songs = try await catalogSongs(batch)
            for id in batch {
                phase = .working(label: "Adding saved songs", done: done, total: total)
                if let song = songs[id] {
                    try await addToLibrary(id) { try await MusicLibrary.shared.add(song) }
                } else {
                    failedCount += 1
                }
                done += 1
            }
        }

        for batch in savedAlbums.chunked(25) {
            let request = MusicCatalogResourceRequest<Album>(matching: \.id, memberOf: batch.map { MusicItemID($0) })
            let albums = try await request.response().items
            for id in batch {
                phase = .working(label: "Adding albums", done: done, total: total)
                if let album = albums.first(where: { $0.id.rawValue == id }) {
                    try await addToLibrary(id) { try await MusicLibrary.shared.add(album) }
                } else {
                    failedCount += 1
                }
                done += 1
            }
        }

        for playlist in readable {
            phase = .working(label: "Building \(playlist.name)", done: done, total: total)
            try await build(playlist)
            done += 1
        }

        phase = .finished
    }

    private func pendingLibraryIDs(kind: String) -> [String] {
        var seen = Set<String>()
        // Spotify lists the newest save first; add oldest first so Apple's "Recently Added" reads the same.
        return items.filter { $0.kind == kind }
            .sorted { $0.position > $1.position }
            .compactMap { progress.matches[$0.matchKey] }
            .filter { !$0.isEmpty && !progress.addedToLibrary.contains($0) && seen.insert($0).inserted }
    }

    private func addToLibrary(_ id: String, _ add: @MainActor () async throws -> Void) async throws {
        try Task.checkCancellation()
        do {
            try await add()
        } catch MusicLibrary.Error.itemAlreadyAdded {
            // Already there, which is what we wanted.
        } catch {
            try noteFailure(error)
            return
        }
        consecutiveFailures = 0
        progress.addedToLibrary.insert(id)
        try store.save(progress)
    }

    private func build(_ playlist: TransferPlaylist) async throws {
        let wanted = items
            .filter { $0.playlistID == playlist.id && $0.isSong }
            .sorted { $0.position < $1.position }
            .compactMap { progress.matches[$0.matchKey] }
            .filter { !$0.isEmpty }
        guard !wanted.isEmpty else { return }

        var state = progress.playlists[playlist.externalID]
        var target: Playlist?
        if let state {
            var request = MusicLibraryRequest<Playlist>()
            request.filter(matching: \.id, equalTo: MusicItemID(state.appleID))
            target = try await request.response().items.first
        }
        if target == nil {
            // New, or deleted in Apple Music since the last run.
            let created = try await MusicLibrary.shared.createPlaylist(
                name: playlist.name, description: playlist.description
            )
            target = created
            state = TransferProgress.PlaylistState(appleID: created.id.rawValue)
            progress.playlists[playlist.externalID] = state
            try store.save(progress)
        }
        guard var target, var state else { return }

        let remaining = TransferProgress.remaining(wanted: wanted, added: state.addedSongIDs)
        for batch in remaining.chunked(25) {
            let songs = try await catalogSongs(batch)
            for id in batch {
                try Task.checkCancellation()
                guard let song = songs[id] else {
                    failedCount += 1
                    continue
                }
                do {
                    target = try await MusicLibrary.shared.add(song, to: target)
                } catch MusicLibrary.Error.itemAlreadyAdded {
                    // Apple Music declined a repeat.
                } catch {
                    try noteFailure(error)
                    continue
                }
                consecutiveFailures = 0
                state.addedSongIDs.append(id)
                progress.playlists[playlist.externalID] = state
                try store.save(progress)
            }
        }
    }

    private func catalogSongs(_ ids: [String]) async throws -> [String: Song] {
        let request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids.map { MusicItemID($0) })
        let songs = try await request.response().items
        return Dictionary(songs.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// One bad song is skipped; a run of failures means something is wrong, so stop.
    private func noteFailure(_ error: any Error) throws {
        failedCount += 1
        consecutiveFailures += 1
        if consecutiveFailures >= 5 {
            throw error
        }
    }
}

enum TransferError: LocalizedError {
    case notAuthorized
    case noSnapshot

    var errorDescription: String? {
        switch self {
        case .notAuthorized: "Allow Rewind to use Apple Music in the Settings app, then try again."
        case .noSnapshot: "No snapshot yet. On the Rewind website, open Settings and choose Copy your library."
        }
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
