import Foundation
import Testing
@testable import Rewind

// MARK: - Fakes

private actor FakeServer: TransferServer {
    var playlists: [TransferPlaylist] = []
    var items: [TransferItem] = []
    var hasSnapshot = true
    private(set) var batches: [TransferUploadBatch] = []
    private(set) var started = 0
    private(set) var completed = 0
    private var completionError: RewindAPIError?

    func failCompletion(with error: RewindAPIError) { completionError = error }

    init(playlists: [TransferPlaylist] = [], items: [TransferItem] = [], hasSnapshot: Bool = true) {
        self.playlists = playlists
        self.items = items
        self.hasSnapshot = hasSnapshot
    }

    func fetchTransferSnapshot() async throws -> TransferSnapshotResponse {
        guard hasSnapshot else { throw RewindAPIError.notFound }
        return TransferSnapshotResponse(playlists: playlists)
    }

    /// Two at a time, so paging is exercised.
    func fetchTransferItems(afterID: Int64) async throws -> TransferItemsResponse {
        let rest = items.filter { $0.id > afterID }
        let page = Array(rest.prefix(2))
        return TransferItemsResponse(
            nextAfterID: page.last?.id ?? afterID, hasMore: rest.count > page.count, items: page
        )
    }

    func startTransferUpload() async throws -> Int64 {
        started += 1
        return 7
    }

    func sendTransferBatch(uploadID: Int64, _ batch: TransferUploadBatch) async throws {
        #expect(uploadID == 7)
        #expect(batch.items.count <= TransferUploadBatch.limit)
        batches.append(batch)
    }

    func completeTransferUpload(id: Int64) async throws {
        if let completionError { throw completionError }
        completed += 1
    }
}

/// A small Apple Music: a catalog to search, a library to read, and a record of everything written.
private actor FakeAppleMusic: AppleMusicHTTP {
    struct Call: Sendable {
        let method: String
        let path: String
        let query: [String: String]
        let body: Data?

        var json: [String: Any] {
            (body.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] ?? [:]
        }

        var trackIDs: [String] {
            (json["data"] as? [[String: String]] ?? []).compactMap { $0["id"] }
        }
    }

    private(set) var calls: [Call] = []
    private var ready = AppleMusicReadiness.ready
    /// Statuses to answer with instead, the next time a request's method and path contain the key.
    private var failures: [(key: String, status: Int)] = []
    /// ISRC code to catalog songs.
    private var catalog: [String: [String]] = [:]
    /// Search term and type to results.
    private var results: [String: [String]] = [:]
    /// Library collection to its pages of resources.
    private var library: [String: [[String]]] = [:]
    private var playlists: Set<String> = []
    private var created = 0

    func set(ready: AppleMusicReadiness) { self.ready = ready }
    func fail(_ key: String, with status: Int) { failures.append((key, status)) }
    func catalog(_ isrc: String, _ songs: String...) { catalog[isrc] = songs }
    func search(_ type: String, _ term: String, _ found: String...) { results["\(type) \(term)"] = found }
    func library(_ collection: String, _ pages: [String]...) { library[collection] = pages }
    func deletePlaylists() { playlists = [] }

    func calls(_ method: String, _ path: String) -> [Call] {
        calls.filter { $0.method == method && $0.path.hasSuffix(path) }
    }

    func readiness() async -> AppleMusicReadiness { ready }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last }
        )
        let call = Call(
            method: request.httpMethod ?? "GET", path: components.path, query: query, body: request.httpBody
        )
        calls.append(call)

        let line = "\(call.method) \(call.path)"
        if let index = failures.firstIndex(where: { line.contains($0.key) }) {
            return (Data(), failures.remove(at: index).status)
        }
        let (status, body) = answer(call)
        return (Data(body.utf8), status)
    }

    private func answer(_ call: Call) -> (Int, String) {
        func list(_ data: [String], next: String? = nil) -> String {
            let next = next.map { #","next":"\#($0)""# } ?? ""
            return #"{"data":[\#(data.joined(separator: ","))]\#(next)}"#
        }
        let path = call.path

        if call.method == "POST" {
            if path.hasSuffix("/me/library/playlists") {
                created += 1
                playlists.insert("p.made\(created)")
                return (201, list([#"{"id":"p.made\#(created)"}"#]))
            }
            return (204, "")
        }
        if path.hasSuffix("/me/storefront") {
            return (200, list([#"{"id":"gb"}"#]))
        }
        if path.hasSuffix("/catalog/gb/songs") {
            let codes = (call.query["filter[isrc]"] ?? "").split(separator: ",")
            return (200, list(codes.flatMap { catalog[String($0)] ?? [] }))
        }
        if path.hasSuffix("/catalog/gb/search") {
            let type = call.query["types"] ?? ""
            let found = results["\(type) \(call.query["term"] ?? "")"] ?? []
            return (200, found.isEmpty ? #"{"results":{}}"# : #"{"results":{"\#(type)":\#(list(found))}}"#)
        }
        let collection = String(path.dropFirst("/v1/me/library/".count))
        if collection.hasPrefix("playlists/"), !collection.hasSuffix("/tracks") {
            let id = String(collection.dropFirst("playlists/".count))
            return playlists.contains(id) ? (200, list([#"{"id":"\#(id)"}"#])) : (404, "")
        }
        guard let pages = library[collection] else { return (404, "") }
        let index = Int(call.query["offset"] ?? "0")!
        let next = index + 1 < pages.count ? "/v1/me/library/\(collection)?offset=\(index + 1)" : nil
        return (200, list(pages[index], next: next))
    }
}

private func resource(
    _ id: String, _ attributes: [String: Any], type: String = "songs", catalog: [String: Any]? = nil
) -> String {
    var object: [String: Any] = ["id": id, "type": type, "attributes": attributes]
    if let catalog {
        object["relationships"] = ["catalog": ["data": [["id": "c.\(id)", "attributes": catalog]]]]
    }
    return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
}

private func item(
    _ id: Int64, _ kind: String, _ name: String,
    isrc: String? = nil, artist: String? = "Artist", album: String? = "Album", playlist: Int64? = nil,
    position: Int64 = 0
) -> TransferItem {
    TransferItem(
        id: id, playlistID: playlist, kind: kind, position: position, isrc: isrc,
        name: name, artistName: artist, albumName: album
    )
}

private func temporaryStore() -> TransferProgressStore {
    TransferProgressStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json"))
}

private func api(_ music: FakeAppleMusic) -> AppleMusicAPI {
    AppleMusicAPI(http: music, sleep: { _ in })
}

private let roadTrip = TransferPlaylist(
    id: 1, externalID: "road", name: "Road trip", description: "For the car", readable: true
)

/// A library with a liked song of each kind of match, an album, an artist and a playlist with a repeat.
private func spotifySnapshot() -> FakeServer {
    FakeServer(
        playlists: [roadTrip],
        items: [
            item(1, "saved_track", "Newest", isrc: "AAA", position: 0),
            item(2, "saved_track", "Older - Remastered 2011", position: 1),
            item(3, "saved_track", "Unfindable", isrc: "ZZZ", position: 2),
            item(4, "saved_album", "Record", position: 0),
            item(5, "followed_artist", "Band", artist: nil, album: nil, position: 0),
            item(6, "playlist_track", "Older - Remastered 2011", playlist: 1, position: 0),
            item(7, "playlist_track", "Newest", isrc: "AAA", playlist: 1, position: 1),
            item(8, "playlist_track", "Newest", isrc: "AAA", playlist: 1, position: 2),
        ]
    )
}

private func appleCatalog() async -> FakeAppleMusic {
    let music = FakeAppleMusic()
    await music.catalog(
        "AAA",
        resource("compilation", ["isrc": "AAA", "name": "Newest", "albumName": "Greatest Hits"]),
        resource("newest", ["isrc": "AAA", "name": "Newest", "albumName": "Album"])
    )
    await music.search("songs", "older Artist", resource("older", ["name": "Older", "artistName": "Artist"]))
    await music.search(
        "songs", "unfindable Artist", resource("cover", ["name": "Unfindable", "artistName": "Cover Band"])
    )
    await music.search("albums", "record Artist", resource("record", ["name": "Record", "artistName": "Artist"]))
    await music.search(
        "artists", "Band",
        resource("tribute", ["name": "Band Tribute"]), resource("band", ["name": "Band"])
    )
    return music
}

// MARK: - Spotify to Apple Music

@Suite("Apple Music transfer")
@MainActor
struct TransferTests {
    @Test("Remaster and guest labels are ignored, but live versions are not")
    func titles() {
        #expect(TransferText.normalized("Come Together - Remastered 2019") == "come together")
        #expect(TransferText.normalized("Come Together (2019 Remaster)") == "come together")
        #expect(TransferText.normalized("Stay (feat. Mikky Ekko)") == "stay")
        #expect(TransferText.normalized("Creep (Live)") != TransferText.normalized("Creep"))
    }

    @Test("Title and artist must both agree")
    func matching() {
        #expect(TransferText.matches(title: "Halo", artist: "Beyoncé", wantedTitle: "halo", wantedArtist: "Beyonce"))
        #expect(TransferText.matches(title: "Song", artist: "A, B & C", wantedTitle: "Song", wantedArtist: "B"))
        #expect(!TransferText.matches(title: "Halo", artist: "Someone Else", wantedTitle: "Halo", wantedArtist: "Beyoncé"))
    }

    @Test("Resuming adds only what is left, keeping intended repeats")
    func resume() {
        #expect(TransferProgress.remaining(wanted: ["a", "b", "a", "c"], added: ["a", "b"]) == ["a", "c"])
        #expect(TransferProgress.remaining(wanted: ["a"], added: ["a"]).isEmpty)
    }

    @Test("Progress survives a relaunch")
    func persistence() throws {
        let store = temporaryStore()
        var progress = TransferProgress()
        progress.matches["isrc:X"] = "123"
        progress.favoritedArtists = ["9"]
        progress.playlists["abc"] = .init(appleID: "p.1", addedSongIDs: ["123"])
        try store.save(progress)
        #expect(store.load() == progress)
    }

    @Test("Matching finds songs, albums and artists, and changes nothing in Apple Music")
    func match() async {
        let music = await appleCatalog()
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: temporaryStore())

        transfer.match()
        await transfer.wait()

        #expect(transfer.errorMessage == nil)
        #expect(transfer.phase == .matched)
        #expect(transfer.songCount == 3)
        #expect(transfer.albumCount == 1)
        #expect(transfer.artistCount == 1)
        #expect(transfer.missing.map(\.name) == ["Unfindable"])
        #expect(await music.calls.allSatisfy { $0.method == "GET" })
        // Both coded songs go in one request.
        #expect(await music.calls("GET", "/catalog/gb/songs").count == 1)
    }

    @Test("Adding saves songs, albums and favorite artists, and builds the playlist in order once")
    func add() async {
        let music = await appleCatalog()
        let store = temporaryStore()
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: store)
        transfer.match()
        await transfer.wait()

        transfer.add()
        await transfer.wait()

        #expect(transfer.errorMessage == nil)
        #expect(transfer.phase == .finished)
        #expect(transfer.failedCount == 0)
        let library = await music.calls("POST", "/me/library")
        // Oldest first, so Apple shows the newest on top. The album's catalog pressing is preferred.
        #expect(library.map(\.query) == [["ids[songs]": "older,newest"], ["ids[albums]": "record"]])
        #expect(await music.calls("POST", "/me/favorites").map(\.query) == [["ids[artists]": "band"]])
        let playlists = await music.calls("POST", "/me/library/playlists")
        #expect(playlists.count == 1)
        #expect((playlists[0].json["attributes"] as? [String: String]) == ["name": "Road trip", "description": "For the car"])
        #expect(await music.calls("POST", "/p.made1/tracks").map(\.trackIDs) == [["older", "newest", "newest"]])

        // A second press, even after a relaunch, does nothing more.
        let again = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: store)
        again.match()
        await again.wait()
        let written = await music.calls.filter { $0.method == "POST" }.count
        again.add()
        await again.wait()
        #expect(await music.calls.filter { $0.method == "POST" }.count == written)

        // Deleted in Apple Music, the playlist is built again.
        await music.deletePlaylists()
        again.add()
        await again.wait()
        #expect(await music.calls("POST", "/p.made2/tracks").map(\.trackIDs) == [["older", "newest", "newest"]])
    }

    @Test("A batch Apple rejects is counted, and the next press finishes the job")
    func partialFailure() async {
        let music = await appleCatalog()
        let store = temporaryStore()
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: store)
        transfer.match()
        await transfer.wait()
        await music.fail("POST /v1/me/library/playlists/p.made1/tracks", with: 500)

        transfer.add()
        await transfer.wait()
        #expect(transfer.phase == .finished)
        #expect(transfer.failedCount == 3)

        transfer.add()
        await transfer.wait()
        #expect(transfer.failedCount == 0)
        // The same playlist, filled this time.
        #expect(await music.calls("POST", "/me/library/playlists").count == 1)
        #expect(await music.calls("POST", "/p.made1/tracks").count == 2)
    }

    @Test("A busy Apple Music is waited for")
    func rateLimit() async {
        let music = await appleCatalog()
        await music.fail("GET /v1/me/storefront", with: 429)
        await music.fail("GET /v1/catalog/gb/songs", with: 503)
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: temporaryStore())

        transfer.match()
        await transfer.wait()

        #expect(transfer.errorMessage == nil)
        #expect(transfer.phase == .matched)
    }

    @Test("A refused account stops at once and says what to check")
    func refused() async {
        let music = await appleCatalog()
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: temporaryStore())
        transfer.match()
        await transfer.wait()
        await music.fail("POST /v1/me/library", with: 403)

        transfer.add()
        await transfer.wait()

        #expect(transfer.errorMessage?.contains("Sync Library") == true)
        #expect(transfer.phase == .matched)
        #expect(await music.calls.filter { $0.method == "POST" }.count == 1)
    }

    @Test("Without permission or a snapshot, it says so")
    func blocked() async {
        let music = await appleCatalog()
        await music.set(ready: .notAuthorized)
        let transfer = AppleMusicTransfer(server: spotifySnapshot(), music: api(music), store: temporaryStore())
        transfer.match()
        await transfer.wait()
        #expect(transfer.phase == .idle)
        #expect(transfer.errorMessage?.contains("Settings") == true)

        await music.set(ready: .ready)
        let empty = AppleMusicTransfer(
            server: FakeServer(hasSnapshot: false), music: api(music), store: temporaryStore()
        )
        empty.match()
        await empty.wait()
        #expect(empty.errorMessage?.hasPrefix("No snapshot yet") == true)
    }
}

// MARK: - Apple Music to Spotify

private func appleLibrary() async -> FakeAppleMusic {
    let music = FakeAppleMusic()
    await music.library(
        "albums",
        [
            resource(
                "l.old", ["name": "Old Album", "artistName": "Band", "trackCount": 10, "dateAdded": "2020-01-01"],
                type: "library-albums", catalog: ["trackCount": 10]
            ),
            resource(
                "l.part", ["name": "Two Songs Of", "artistName": "Band", "trackCount": 2, "dateAdded": "2025-01-01"],
                type: "library-albums", catalog: ["trackCount": 12]
            ),
        ],
        [resource("l.rip", ["name": "From A CD", "artistName": "Me", "trackCount": 8], type: "library-albums")]
    )
    await music.library(
        "songs",
        [resource(
            "i.old", ["name": "Older song", "artistName": "Band", "albumName": "Old Album"],
            type: "library-songs", catalog: ["isrc": "OLD"]
        )],
        [
            resource(
                "i.new", ["name": "Newer song", "artistName": "Band", "albumName": "Two Songs Of"],
                type: "library-songs", catalog: ["isrc": "NEW"]
            ),
            resource("i.upload", ["name": "My demo", "artistName": "Me"], type: "library-songs"),
        ]
    )
    await music.library(
        "artists",
        [
            resource("r.fav", ["name": "Band", "inFavorites": true], type: "library-artists"),
            resource("r.other", ["name": "Passing fancy", "inFavorites": false], type: "library-artists"),
        ]
    )
    await music.library(
        "playlists",
        [
            resource("p.mine", ["name": "Mine", "canEdit": true, "description": ["standard": "Hello"]]),
            resource("p.apple", ["name": "Apple curated", "canEdit": false]),
            resource("p.empty", ["name": "Empty", "canEdit": true]),
        ]
    )
    await music.library(
        "playlists/p.mine/tracks",
        [
            resource("i.old", ["name": "Older song", "artistName": "Band"], type: "library-songs"),
            resource("v.1", ["name": "A video", "artistName": "Band"], type: "library-music-videos"),
            resource("i.old", ["name": "Older song", "artistName": "Band"], type: "library-songs"),
        ]
    )
    // No entry for p.empty's tracks: Apple answers 404 for those.
    return music
}

@Suite("Apple Music export")
@MainActor
struct ExportTests {
    @Test("Sends songs newest first, whole albums, favorite artists and the user's own playlists")
    func export() async {
        let music = await appleLibrary()
        let server = FakeServer()
        let export = AppleMusicExport(server: server, music: api(music))

        export.send()
        await export.wait()

        #expect(export.errorMessage == nil)
        #expect(export.phase == .finished(.init(songs: 3, albums: 1, artists: 1, playlists: 1)))
        #expect(await server.completed == 1)
        let batches = await server.batches
        let songs = batches[0].items
        // Songs have no date of their own, so their album's stands in.
        #expect(songs.map(\.name) == ["Newer song", "Older song", "My demo"])
        #expect(songs.map(\.position) == [0, 1, 2])
        #expect(songs.map(\.isrc) == ["NEW", "OLD", nil])
        #expect(batches[1].items.map(\.name) == ["Old Album"])
        #expect(batches[2].items.map(\.name) == ["Band"])
        #expect(batches.count == 4)
        #expect(batches[3].playlist == .init(externalID: "p.mine", name: "Mine", description: "Hello"))
        #expect(batches[3].items.map(\.externalID) == ["i.old", "i.old"])
        #expect(await music.calls.allSatisfy { $0.method == "GET" })
        // Every page keeps asking for the catalog details.
        #expect(await music.calls("GET", "/library/songs").map { $0.query["include"] } == ["catalog", "catalog"])
    }

    @Test("A large library goes in batches the server accepts")
    func batches() async {
        let music = await appleLibrary()
        await music.library(
            "songs",
            (0..<1_201).map { resource("i.\($0)", ["name": "Song \($0)", "artistName": "Band"], type: "library-songs") }
        )
        let server = FakeServer()
        let export = AppleMusicExport(server: server, music: api(music))

        export.send()
        await export.wait()

        #expect(await server.batches.prefix(3).map(\.items.count) == [500, 500, 201])
    }

    @Test("A server still busy with the last upload is explained")
    func serverBusy() async {
        let server = FakeServer()
        await server.failCompletion(with: .serverError(409, ""))
        let export = AppleMusicExport(server: server, music: api(await appleLibrary()))

        export.send()
        await export.wait()

        #expect(export.phase == .idle)
        #expect(export.errorMessage?.contains("still adding") == true)
    }

    @Test("If Apple Music cannot be read, the server is left alone")
    func readFailure() async {
        let music = await appleLibrary()
        await music.fail("GET /v1/me/library/artists", with: 403)
        let server = FakeServer()
        let export = AppleMusicExport(server: server, music: api(music))

        export.send()
        await export.wait()

        #expect(export.phase == .idle)
        #expect(export.errorMessage?.contains("Sync Library") == true)
        #expect(await server.started == 0)
    }
}
