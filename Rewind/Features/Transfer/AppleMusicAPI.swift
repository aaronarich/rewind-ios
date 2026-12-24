import Foundation

/// Sends Apple Music API requests. The MusicKit implementation adds the developer and user tokens.
protocol AppleMusicHTTP: Sendable {
    /// Asks for permission if needed, and says whether the library can be read and changed.
    func readiness() async -> AppleMusicReadiness
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

enum AppleMusicReadiness: Sendable, Equatable {
    case ready, notAuthorized, noSyncLibrary
}

struct AppleMusicError: LocalizedError, Equatable {
    let status: Int

    /// The account itself is refused, so carrying on with the next item would fail the same way.
    var stopsEverything: Bool { status == 401 || status == 403 || status == 429 }

    var errorDescription: String? {
        switch status {
        case 401, 403:
            "Apple Music refused. Check that you have an Apple Music subscription and that "
                + "Sync Library is on (Settings, then Apps, then Music)."
        case 429: "Apple Music asked Rewind to slow down. Try again in a few minutes."
        default: "Apple Music returned an error (\(status)). Try again."
        }
    }
}

/// One song, album, artist or playlist, from the catalog or the user's library.
struct AppleResource: Decodable, Sendable {
    struct Attributes: Decodable, Sendable {
        struct Description: Decodable, Sendable {
            var standard: String?
        }

        var name: String?
        var artistName: String?
        var albumName: String?
        var isrc: String?
        var trackCount: Int?
        var dateAdded: String?
        var inFavorites: Bool?
        var canEdit: Bool?
        var description: Description?
    }

    struct Relationships: Decodable, Sendable {
        struct Related: Decodable, Sendable {
            var data: [AppleResource]?
        }

        var catalog: Related?
    }

    let id: String
    var type: String?
    var attributes: Attributes?
    var relationships: Relationships?

    var name: String { attributes?.name ?? "" }
    /// The catalog's version of a library item, where Apple has one.
    var catalog: AppleResource? { relationships?.catalog?.data?.first }
}

private struct AppleList: Decodable {
    var data: [AppleResource]?
    /// The path of the following page, when there is one.
    var next: String?
}

private struct AppleSearch: Decodable {
    var results: [String: AppleList]?
}

/// The parts of the Apple Music API a library transfer needs.
struct AppleMusicAPI: Sendable {
    let http: any AppleMusicHTTP
    /// Replaced in tests so they need not wait.
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    private static let attempts = 4

    func readiness() async -> AppleMusicReadiness {
        await http.readiness()
    }

    // MARK: - Catalog

    func storefront() async throws -> String {
        let list = try await get("/v1/me/storefront")
        guard let id = list.data?.first?.id else { throw AppleMusicError(status: 404) }
        return id
    }

    /// At most 25 codes at a time.
    func songs(isrcs: [String], storefront: String) async throws -> [AppleResource] {
        try await get(
            "/v1/catalog/\(storefront)/songs",
            query: [URLQueryItem(name: "filter[isrc]", value: isrcs.joined(separator: ","))]
        ).data ?? []
    }

    /// `type` is `songs`, `albums` or `artists`.
    func search(_ term: String, type: String, storefront: String) async throws -> [AppleResource] {
        let data = try await send(
            "GET", "/v1/catalog/\(storefront)/search",
            query: [
                URLQueryItem(name: "term", value: term),
                URLQueryItem(name: "types", value: type),
                URLQueryItem(name: "limit", value: "10"),
            ]
        )
        return try JSONDecoder().decode(AppleSearch.self, from: data).results?[type]?.data ?? []
    }

    // MARK: - Writing

    /// Adding something already in the library does nothing.
    func addToLibrary(songIDs: [String] = [], albumIDs: [String] = []) async throws {
        var query: [URLQueryItem] = []
        if !songIDs.isEmpty {
            query.append(URLQueryItem(name: "ids[songs]", value: songIDs.joined(separator: ",")))
        }
        if !albumIDs.isEmpty {
            query.append(URLQueryItem(name: "ids[albums]", value: albumIDs.joined(separator: ",")))
        }
        guard !query.isEmpty else { return }
        _ = try await send("POST", "/v1/me/library", query: query)
    }

    func favorite(artistIDs: [String]) async throws {
        guard !artistIDs.isEmpty else { return }
        _ = try await send(
            "POST", "/v1/me/favorites",
            query: [URLQueryItem(name: "ids[artists]", value: artistIDs.joined(separator: ","))]
        )
    }

    /// Returns the new playlist's library ID.
    func createPlaylist(name: String, description: String?) async throws -> String {
        var attributes = ["name": name]
        attributes["description"] = description
        let body = try JSONSerialization.data(withJSONObject: ["attributes": attributes])
        let data = try await send("POST", "/v1/me/library/playlists", body: body)
        guard let id = try JSONDecoder().decode(AppleList.self, from: data).data?.first?.id else {
            throw AppleMusicError(status: 500)
        }
        return id
    }

    func playlistExists(_ id: String) async throws -> Bool {
        do {
            _ = try await get("/v1/me/library/playlists/\(id)")
            return true
        } catch let error as AppleMusicError where error.status == 404 {
            return false
        }
    }

    func addTracks(_ songIDs: [String], toPlaylist id: String) async throws {
        let body = try JSONSerialization.data(
            withJSONObject: ["data": songIDs.map { ["id": $0, "type": "songs"] }]
        )
        // A playlist made a moment ago can take a little while to appear.
        _ = try await send("POST", "/v1/me/library/playlists/\(id)/tracks", body: body, retryNotFound: true)
    }

    // MARK: - Reading the library

    /// Every page of a library collection, such as `songs` or `playlists/p.abc/tracks`.
    func library(
        _ collection: String,
        query: [URLQueryItem] = [],
        onPage: @Sendable (Int) async -> Void = { _ in }
    ) async throws -> [AppleResource] {
        let parameters = query + [URLQueryItem(name: "limit", value: "100")]
        var path = "/v1/me/library/\(collection)"
        var all: [AppleResource] = []
        while true {
            let page = try await get(path, query: parameters)
            all += page.data ?? []
            await onPage(all.count)
            // `next` carries only the offset, so the other parameters are sent again.
            guard let next = page.next else { return all }
            path = next
        }
    }

    // MARK: - HTTP

    private func get(_ path: String, query: [URLQueryItem] = []) async throws -> AppleList {
        try JSONDecoder().decode(AppleList.self, from: await send("GET", path, query: query))
    }

    private func send(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        retryNotFound: Bool = false
    ) async throws -> Data {
        var components = URLComponents(string: "https://api.music.apple.com" + path)!
        let present = components.queryItems ?? []
        let added = query.filter { item in !present.contains { $0.name == item.name } }
        if !present.isEmpty || !added.isEmpty {
            components.queryItems = present + added
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        var attempt = 1
        while true {
            try Task.checkCancellation()
            let (data, status) = try await http.send(request)
            if (200..<300).contains(status) {
                return data
            }
            // A failed write may still have happened, so only reads are repeated after a server error.
            let retryable = status == 429
                || (method == "GET" && status >= 500)
                || (retryNotFound && status == 404)
            guard retryable, attempt < Self.attempts else {
                throw AppleMusicError(status: status)
            }
            try await sleep(.seconds(1 << (attempt - 1)))
            attempt += 1
        }
    }
}
