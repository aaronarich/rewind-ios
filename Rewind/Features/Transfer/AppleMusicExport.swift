import Foundation
import Observation

/// Reads the Apple Music library and sends a copy to the Rewind server, which puts it into Spotify.
/// Apple Music is only read.
@MainActor
@Observable
final class AppleMusicExport {
    struct Summary: Equatable {
        var songs = 0
        var albums = 0
        var artists = 0
        var playlists = 0
    }

    enum Phase: Equatable {
        case idle
        case working(label: String, done: Int, total: Int)
        case finished(Summary)
    }

    private(set) var phase: Phase = .idle
    private(set) var errorMessage: String?

    private let server: any TransferServer
    private let music: AppleMusicAPI
    private let onWorkingChange: @MainActor (Bool) -> Void
    private var task: Task<Void, Never>?

    var isWorking: Bool { task != nil }

    init(
        server: any TransferServer,
        music: AppleMusicAPI,
        onWorkingChange: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.server = server
        self.music = music
        self.onWorkingChange = onWorkingChange
    }

    func send() {
        guard task == nil else { return }
        errorMessage = nil
        onWorkingChange(true)
        task = Task {
            do {
                phase = .finished(try await upload())
            } catch is CancellationError {
                phase = .idle
            } catch RewindAPIError.notFound {
                errorMessage = TransferError.serverTooOld
                phase = .idle
            } catch RewindAPIError.serverError(409, _) {
                errorMessage = TransferError.serverBusy
                phase = .idle
            } catch {
                errorMessage = error.localizedDescription
                phase = .idle
            }
            onWorkingChange(false)
            task = nil
        }
    }

    func stop() {
        task?.cancel()
    }

    func wait() async {
        await task?.value
    }

    func reset() {
        task?.cancel()
        phase = .idle
        errorMessage = nil
    }

    private func reading(_ label: String, _ count: Int = 0) {
        phase = .working(label: label, done: count, total: 0)
    }

    private func upload() async throws -> Summary {
        reading("Checking Apple Music")
        switch await music.readiness() {
        case .ready: break
        case .notAuthorized: throw TransferError.notAuthorized
        case .noSyncLibrary: throw TransferError.noSyncLibrary
        }

        let catalog = [URLQueryItem(name: "include", value: "catalog")]
        // Read everything before telling the server, so a failure here changes nothing there.
        reading("Reading albums")
        let libraryAlbums = try await music.library("albums", query: catalog) { count in
            await self.reading("Reading albums", count)
        }
        reading("Reading songs")
        let librarySongs = try await music.library("songs", query: catalog) { count in
            await self.reading("Reading songs", count)
        }
        reading("Reading artists")
        let libraryArtists = try await music.library(
            "artists", query: [URLQueryItem(name: "extend", value: "inFavorites")]
        )
        reading("Reading playlists")
        let libraryPlaylists = try await music.library("playlists")

        let songs = Self.savedSongs(librarySongs, albums: libraryAlbums)
        let albums = Self.savedAlbums(libraryAlbums)
        let artists = Self.favoriteArtists(libraryArtists)
        // Only the user's own playlists: the ones Apple curates cannot be copied.
        let playlists = libraryPlaylists.filter { $0.attributes?.canEdit == true && !$0.name.isEmpty }

        var summary = Summary(songs: songs.count, albums: albums.count, artists: artists.count)
        let total = songs.count + albums.count + artists.count + playlists.count
        var done = 0

        let upload = try await server.startTransferUpload()
        for items in [songs, albums, artists] {
            for batch in items.chunked(TransferUploadBatch.limit) {
                try Task.checkCancellation()
                phase = .working(label: "Sending your library", done: done, total: total)
                try await server.sendTransferBatch(uploadID: upload, TransferUploadBatch(items: batch))
                done += batch.count
            }
        }

        for playlist in playlists {
            try Task.checkCancellation()
            phase = .working(label: "Sending \(playlist.name)", done: done, total: total)
            let tracks = Self.playlistSongs(try await tracks(of: playlist.id))
            let header = TransferUploadBatch.Playlist(
                externalID: playlist.id,
                name: String(playlist.name.prefix(500)),
                description: playlist.attributes?.description?.standard.map { String($0.prefix(2000)) }
            )
            for batch in tracks.chunked(TransferUploadBatch.limit) {
                try await server.sendTransferBatch(
                    uploadID: upload, TransferUploadBatch(playlist: header, items: batch)
                )
            }
            if !tracks.isEmpty {
                summary.playlists += 1
            }
            done += 1
        }

        try await server.completeTransferUpload(id: upload)
        return summary
    }

    private func tracks(of playlist: String) async throws -> [AppleResource] {
        do {
            return try await music.library(
                "playlists/\(playlist)/tracks", query: [URLQueryItem(name: "include", value: "catalog")]
            )
        } catch let error as AppleMusicError where error.status == 404 {
            // Apple answers "not found" for an empty playlist.
            return []
        }
    }

    // MARK: - What to send

    private static func item(_ resource: AppleResource, kind: String, position: Int) -> TransferUploadBatch.Item {
        func clipped(_ text: String?) -> String? {
            text.map { String($0.prefix(500)) }
        }
        return TransferUploadBatch.Item(
            kind: kind,
            position: position,
            externalID: String(resource.id.prefix(255)),
            isrc: resource.catalog?.attributes?.isrc.flatMap { $0.count <= 32 ? $0 : nil },
            name: clipped(resource.name) ?? "",
            artistName: clipped(resource.attributes?.artistName),
            albumName: clipped(resource.attributes?.albumName)
        )
    }

    private static func items(_ resources: [AppleResource], kind: String) -> [TransferUploadBatch.Item] {
        resources
            .filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .enumerated()
            .map { item($0.element, kind: kind, position: $0.offset) }
    }

    /// Newest first, as far as Apple says: songs carry no date, so their album's date stands in.
    static func savedSongs(_ songs: [AppleResource], albums: [AppleResource]) -> [TransferUploadBatch.Item] {
        func key(_ album: String?, _ artist: String?) -> String {
            "\(TransferText.normalized(album ?? ""))|\(TransferText.normalized(artist ?? ""))"
        }
        let added = Dictionary(
            albums.map { (key($0.name, $0.attributes?.artistName), $0.attributes?.dateAdded ?? "") },
            uniquingKeysWith: max
        )
        let dated = songs.enumerated().map { offset, song in
            (offset: offset, date: added[key(song.attributes?.albumName, song.attributes?.artistName)] ?? "", song: song)
        }
        let newestFirst = dated.sorted { $0.date != $1.date ? $0.date > $1.date : $0.offset < $1.offset }
        return items(newestFirst.map(\.song), kind: TransferKind.savedTrack)
    }

    /// Albums in the library only as a few songs are not saved albums; their songs go on their own.
    static func savedAlbums(_ albums: [AppleResource]) -> [TransferUploadBatch.Item] {
        let complete = albums.filter { album in
            guard let owned = album.attributes?.trackCount,
                  let whole = album.catalog?.attributes?.trackCount
            else { return false }
            return owned >= whole
        }
        let newestFirst = complete.sorted { ($0.attributes?.dateAdded ?? "") > ($1.attributes?.dateAdded ?? "") }
        return items(newestFirst, kind: TransferKind.savedAlbum)
    }

    static func favoriteArtists(_ artists: [AppleResource]) -> [TransferUploadBatch.Item] {
        items(artists.filter { $0.attributes?.inFavorites == true }, kind: TransferKind.followedArtist)
    }

    /// Music videos cannot go in a Spotify playlist.
    static func playlistSongs(_ tracks: [AppleResource]) -> [TransferUploadBatch.Item] {
        items(
            tracks.filter { !($0.type ?? "").contains("music-video") },
            kind: TransferKind.playlistTrack
        )
    }
}
