import Foundation

// MARK: - `/api/transfer` DTOs

struct TransferSnapshotResponse: Decodable, Sendable {
    let playlists: [TransferPlaylist]
}

struct TransferPlaylist: Decodable, Sendable, Identifiable {
    let id: Int64
    let externalID: String
    let name: String
    let description: String?
    let readable: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, description, readable
        case externalID = "external_id"
    }
}

struct TransferItemsResponse: Decodable, Sendable {
    let nextAfterID: Int64
    let hasMore: Bool
    let items: [TransferItem]

    enum CodingKeys: String, CodingKey {
        case items
        case nextAfterID = "next_after_id"
        case hasMore = "has_more"
    }
}

struct TransferItem: Decodable, Sendable, Identifiable {
    let id: Int64
    let playlistID: Int64?
    let kind: String
    let position: Int64
    let isrc: String?
    let name: String
    let artistName: String?
    let albumName: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, position, isrc, name
        case playlistID = "playlist_id"
        case artistName = "artist_name"
        case albumName = "album_name"
    }

    var isSong: Bool { kind == TransferKind.savedTrack || kind == TransferKind.playlistTrack }
    var isAlbum: Bool { kind == TransferKind.savedAlbum }
    var isArtist: Bool { kind == TransferKind.followedArtist }

    /// Identifies the same song, album or artist wherever it appears, and across snapshots.
    var matchKey: String {
        if isSong, let isrc, !isrc.isEmpty {
            return "isrc:\(isrc.uppercased())"
        }
        if isArtist {
            return "artist:\(TransferText.normalized(name))"
        }
        let type = isAlbum ? "album" : "song"
        return "\(type):\(TransferText.normalized(name))|\(TransferText.normalized(artistName ?? ""))"
    }
}

enum TransferKind {
    static let savedTrack = "saved_track"
    static let savedAlbum = "saved_album"
    static let followedArtist = "followed_artist"
    static let playlistTrack = "playlist_track"
}

// MARK: - Uploading an Apple Music library

struct TransferUploadBatch: Encodable, Sendable, Equatable {
    struct Playlist: Encodable, Sendable, Equatable {
        let externalID: String
        let name: String
        let description: String?

        enum CodingKeys: String, CodingKey {
            case name, description
            case externalID = "external_id"
        }
    }

    struct Item: Encodable, Sendable, Equatable {
        let kind: String
        let position: Int
        let externalID: String
        var isrc: String?
        let name: String
        var artistName: String?
        var albumName: String?

        enum CodingKeys: String, CodingKey {
            case kind, position, isrc, name
            case externalID = "external_id"
            case artistName = "artist_name"
            case albumName = "album_name"
        }
    }

    /// Set when the items are the songs of a playlist.
    var playlist: Playlist?
    let items: [Item]

    /// The most items the server takes at once.
    static let limit = 500
}

struct TransferUploadStarted: Decodable, Sendable {
    let snapshotID: Int64

    enum CodingKeys: String, CodingKey {
        case snapshotID = "snapshot_id"
    }
}

/// The half of a transfer that lives on the Rewind server.
protocol TransferServer: Sendable {
    func fetchTransferSnapshot() async throws -> TransferSnapshotResponse
    func fetchTransferItems(afterID: Int64) async throws -> TransferItemsResponse
    func startTransferUpload() async throws -> Int64
    func sendTransferBatch(uploadID: Int64, _ batch: TransferUploadBatch) async throws
    func completeTransferUpload(id: Int64) async throws
}

// MARK: - Matching rules

/// A wrong song is worse than a missing one, so title and artist must both agree.
enum TransferText {
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            // Spotify and Apple label remasters and guest artists differently.
            .replacing(/\s*[\(\[][^\)\]]*remaster[^\)\]]*[\)\]]/, with: "")
            .replacing(/\s*[\(\[](feat\.|with )[^\)\]]*[\)\]]/, with: "")
            .replacing(/\s+-\s+[^-]*remaster.*$/, with: "")
            .replacing("’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func matches(title: String, artist: String, wantedTitle: String, wantedArtist: String) -> Bool {
        guard normalized(title) == normalized(wantedTitle) else { return false }
        let wanted = normalized(wantedArtist)
        let found = normalized(artist)
        if found == wanted { return true }
        // Apple credits collaborations in one string; Spotify sends us the first artist only.
        return found.split(separator: /\s*(,|&)\s*/).contains { $0 == wanted }
    }
}

// MARK: - Saved progress

/// Everything needed to carry on after the app is closed. An empty match means "looked, not found".
struct TransferProgress: Codable, Sendable, Equatable {
    struct PlaylistState: Codable, Sendable, Equatable {
        var appleID: String
        var addedSongIDs: [String] = []
    }

    var matches: [String: String] = [:]
    var addedToLibrary: Set<String> = []
    var favoritedArtists: Set<String> = []
    /// Keyed by the Spotify playlist ID, which stays the same from one snapshot to the next.
    var playlists: [String: PlaylistState] = [:]

    /// The songs still to append, keeping order and intentional repeats.
    static func remaining(wanted: [String], added: [String]) -> [String] {
        var counts = added.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return wanted.filter { id in
            guard let count = counts[id], count > 0 else { return true }
            counts[id] = count - 1
            return false
        }
    }
}

struct TransferProgressStore: Sendable {
    let url: URL

    init(url: URL = URL.applicationSupportDirectory.appending(path: "apple-music-transfer.json")) {
        self.url = url
    }

    func load() -> TransferProgress {
        guard let data = try? Data(contentsOf: url),
              let progress = try? JSONDecoder().decode(TransferProgress.self, from: data)
        else { return TransferProgress() }
        return progress
    }

    func save(_ progress: TransferProgress) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(progress).write(to: url, options: .atomic)
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
