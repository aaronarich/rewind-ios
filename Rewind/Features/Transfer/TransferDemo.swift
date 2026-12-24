#if DEBUG
import Foundation

/// Canned data for both halves of a transfer, so UI tests can walk the screens with no server,
/// account or subscription. Turned on by the `-RewindDemoTransfer` launch argument.
struct DemoTransferServer: TransferServer {
    static let launchArgument = "-RewindDemoTransfer"

    func fetchTransferSnapshot() async throws -> TransferSnapshotResponse {
        TransferSnapshotResponse(playlists: [
            TransferPlaylist(
                id: 1, externalID: "road", name: "Road trip", description: nil, readable: true
            ),
            TransferPlaylist(
                id: 2, externalID: "mix", name: "Somebody else's mix", description: nil, readable: false
            ),
        ])
    }

    func fetchTransferItems(afterID: Int64) async throws -> TransferItemsResponse {
        func item(_ id: Int64, _ kind: String, _ name: String, playlist: Int64? = nil) -> TransferItem {
            TransferItem(
                id: id, playlistID: playlist, kind: kind, position: id, isrc: nil,
                name: name, artistName: "Demo Artist", albumName: "Demo Album"
            )
        }
        return TransferItemsResponse(nextAfterID: 6, hasMore: false, items: [
            item(1, TransferKind.savedTrack, "First Song"),
            item(2, TransferKind.savedTrack, "Unfindable Song"),
            item(3, TransferKind.savedAlbum, "Demo Album"),
            item(4, TransferKind.followedArtist, "Demo Artist"),
            item(5, TransferKind.playlistTrack, "First Song", playlist: 1),
            item(6, TransferKind.playlistTrack, "Second Song", playlist: 1),
        ])
    }

    func startTransferUpload() async throws -> Int64 { 1 }
    func sendTransferBatch(uploadID: Int64, _ batch: TransferUploadBatch) async throws {}
    func completeTransferUpload(id: Int64) async throws {}
}

struct DemoAppleMusic: AppleMusicHTTP {
    func readiness() async -> AppleMusicReadiness { .ready }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let path = request.url?.path ?? ""
        let query = request.url?.query(percentEncoded: false) ?? ""
        if request.httpMethod == "POST" {
            return path.hasSuffix("/playlists")
                ? (Data(#"{"data":[{"id":"p.demo","type":"library-playlists"}]}"#.utf8), 201)
                : (Data(), 204)
        }
        return (Data(body(path, query).utf8), 200)
    }

    private func body(_ path: String, _ query: String) -> String {
        if path.hasSuffix("/storefront") {
            return #"{"data":[{"id":"us"}]}"#
        }
        if path.hasSuffix("/search") {
            if query.contains("unfindable") { return #"{"results":{}}"# }
            let type = query.contains("types=artists") ? "artists" : query.contains("types=albums") ? "albums" : "songs"
            let name = query.contains("second song") ? "Second Song"
                : type == "songs" ? "First Song"
                : type == "albums" ? "Demo Album" : "Demo Artist"
            return #"{"results":{"\#(type)":{"data":[{"id":"\#(name.count)\#(type)","attributes":{"name":"\#(name)","artistName":"Demo Artist"}}]}}}"#
        }
        if path.hasSuffix("/library/albums") {
            return #"{"data":[{"id":"l.1","attributes":{"name":"Demo Album","artistName":"Demo Artist","trackCount":10},"relationships":{"catalog":{"data":[{"id":"1","attributes":{"trackCount":10}}]}}}]}"#
        }
        if path.hasSuffix("/library/songs") || path.hasSuffix("/tracks") {
            return #"{"data":[{"id":"i.1","type":"library-songs","attributes":{"name":"First Song","artistName":"Demo Artist"}},{"id":"i.2","type":"library-songs","attributes":{"name":"Second Song","artistName":"Demo Artist"}}]}"#
        }
        if path.hasSuffix("/library/artists") {
            return #"{"data":[{"id":"r.1","attributes":{"name":"Demo Artist","inFavorites":true}}]}"#
        }
        if path.hasSuffix("/library/playlists") {
            return #"{"data":[{"id":"p.1","attributes":{"name":"Road trip","canEdit":true}}]}"#
        }
        return #"{"data":[]}"#
    }
}
#endif
