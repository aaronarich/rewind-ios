import Foundation

enum RewindAPIError: LocalizedError, Sendable, Equatable {
    case invalidBaseURL
    case unauthorized
    case notFound
    case rateLimited
    case serverError(Int, String)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "Invalid Rewind server URL."
        case .unauthorized: "API token was rejected by Rewind. Check your token in Settings."
        case .notFound: "Endpoint or user was not found on this Rewind server."
        case .rateLimited: "Rate limit reached — will retry shortly."
        case .serverError(let code, let msg): "Server error (\(code)): \(msg)"
        case .decodingError(let msg): "Could not parse server response: \(msg)"
        case .networkError(let msg): "Network error: \(msg)"
        }
    }
}

/// Typed async/await HTTP client for Rewind's public JSON API, ListenBrainz `/1/*` endpoints,
/// and the optional `/api/sync/listens` incremental mirror endpoint.
actor RewindAPIClient: TransferServer {
    private let session: URLSession
    private var baseURL: URL
    private var apiToken: String?
    private var etagCache: [URL: String] = [:]
    private var etagBodyCache: [URL: Data] = [:]
    private var inertiaVersion: String?

    init(
        baseURL: URL = URL(string: "https://rewind.aarich.dev")!,
        apiToken: String? = nil,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.apiToken = apiToken
        self.session = session
    }

    func configure(baseURL: URL, apiToken: String?) {
        self.baseURL = baseURL
        self.apiToken = apiToken
        self.etagCache.removeAll()
        self.etagBodyCache.removeAll()
        self.inertiaVersion = nil
    }

    func currentBaseURL() -> URL {
        baseURL
    }

    // MARK: - Discovery & Auth

    func fetchVersion() async throws -> VersionResponse {
        try await get(path: "/api/version")
    }

    func validateToken(_ token: String) async throws -> ValidateTokenResponse {
        guard let url = buildURL(path: "/1/validate-token") else {
            throw RewindAPIError.invalidBaseURL
        }
        var request = URLRequest(url: url)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await perform(request)
    }

    // MARK: - Public JSON API

    func fetchNowPlaying(username: String) async throws -> PublicNowPlayingResponse {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        return try await get(path: "/api/users/\(encoded)/now-playing")
    }

    func fetchRecent(username: String, page: Int = 1, limit: Int = 100) async throws -> PublicRecentResponse {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        return try await get(
            path: "/api/users/\(encoded)/recent",
            queryItems: [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "limit", value: String(min(max(limit, 1), 100))),
            ]
        )
    }

    /// Unified server-computed listening stats for `7d`, `30d`, `90d`, `365d`, or `all`.
    func fetchStats(username: String, range: StatsRange, limit: Int = 10) async throws -> ListeningStats {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        let response: PublicStatsResponse = try await get(
            path: "/api/users/\(encoded)/stats",
            queryItems: [
                URLQueryItem(name: "range", value: range.rawValue),
                URLQueryItem(name: "limit", value: String(min(max(limit, 1), 50))),
            ],
            useETag: true
        )
        return response.stats.toDomain(requestedRange: range)
    }

    // MARK: - On-Demand Inertia JSON Drill-Down Reports (`/user/{username}/{artist|album|track}`)

    func fetchArtistReport(username: String, artist: String, year: Int? = nil) async throws -> ArtistReport {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        var items = [URLQueryItem(name: "name", value: artist)]
        if let year {
            items.append(URLQueryItem(name: "year", value: String(year)))
        }
        let page: InertiaEnvelope<ArtistPagePropsDTO> = try await getInertia(
            path: "/user/\(encoded)/artist",
            queryItems: items
        )
        return page.props.toDomain()
    }

    func fetchAlbumReport(username: String, artist: String, album: String) async throws -> AlbumReport {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        let page: InertiaEnvelope<AlbumPagePropsDTO> = try await getInertia(
            path: "/user/\(encoded)/album",
            queryItems: [
                URLQueryItem(name: "artist", value: artist),
                URLQueryItem(name: "name", value: album),
            ]
        )
        return page.props.toDomain()
    }

    func fetchTrackReport(username: String, artist: String, track: String) async throws -> TrackReport {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        let page: InertiaEnvelope<TrackPagePropsDTO> = try await getInertia(
            path: "/user/\(encoded)/track",
            queryItems: [
                URLQueryItem(name: "artist", value: artist),
                URLQueryItem(name: "name", value: track),
            ]
        )
        return page.props.toDomain()
    }

    // MARK: - Incremental Sync API (requires the lightweight backend patch)

    func fetchSyncBatch(afterID: Int64, limit: Int = 1000) async throws -> SyncListensResponse {
        try await get(
            path: "/api/sync/listens",
            queryItems: [
                URLQueryItem(name: "after_id", value: String(afterID)),
                URLQueryItem(name: "limit", value: String(min(max(limit, 1), 1000))),
            ],
            authenticated: true
        )
    }

    func deleteRemoteListen(id: Int64) async throws {
        guard let url = buildURL(path: "/api/sync/listens/\(id)") else {
            throw RewindAPIError.invalidBaseURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if let token = apiToken, !token.isEmpty {
            request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        }
        let (_, response) = try await executeRaw(request)
        guard (200..<300).contains(response.statusCode) else {
            throw mapStatus(response.statusCode, body: "")
        }
    }

    // MARK: - Library Transfer (`/api/transfer`)

    func fetchTransferSnapshot() async throws -> TransferSnapshotResponse {
        try await get(path: "/api/transfer", authenticated: true)
    }

    func fetchTransferItems(afterID: Int64) async throws -> TransferItemsResponse {
        try await get(
            path: "/api/transfer/items",
            queryItems: [
                URLQueryItem(name: "after_id", value: String(afterID)),
                URLQueryItem(name: "limit", value: "1000"),
            ],
            authenticated: true
        )
    }

    func startTransferUpload() async throws -> Int64 {
        let started: TransferUploadStarted = try await post(path: "/api/transfer/uploads", body: nil)
        return started.snapshotID
    }

    func sendTransferBatch(uploadID: Int64, _ batch: TransferUploadBatch) async throws {
        let _: Ignored = try await post(
            path: "/api/transfer/uploads/\(uploadID)/batches", body: try JSONEncoder().encode(batch)
        )
    }

    func completeTransferUpload(id: Int64) async throws {
        let _: Ignored = try await post(path: "/api/transfer/uploads/\(id)/completion", body: nil)
    }

    private struct Ignored: Decodable {}

    /// An authenticated JSON `POST`. These calls are safe to repeat, so a busy server is waited for.
    private func post<T: Decodable>(path: String, body: Data?) async throws -> T {
        guard let token = apiToken, !token.isEmpty else {
            throw RewindAPIError.unauthorized
        }
        guard let url = buildURL(path: path) else {
            throw RewindAPIError.invalidBaseURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        for _ in 1...4 {
            do {
                return try await perform(request)
            } catch RewindAPIError.rateLimited {
                try await Task.sleep(for: .seconds(20))
            }
        }
        return try await perform(request)
    }

    // MARK: - ListenBrainz Submission API (`/1/submit-listens`)

    func submitPlayingNow(_ track: NowPlayingTrack) async throws {
        let payload = SubmitListensRequest(
            listenType: "playing_now",
            payload: [
                SubmitListenItem(
                    listenedAt: nil,
                    trackMetadata: SubmitTrackMetadata(
                        artistName: track.artistName,
                        trackName: track.trackName,
                        releaseName: track.releaseName,
                        additionalInfo: SubmitAdditionalInfo(
                            durationMs: track.durationMs,
                            isrc: nil,
                            musicServiceName: track.source,
                            submissionClient: "Rewind iOS",
                            submissionClientVersion: "1.0",
                            artworkURL: track.artworkURL
                        )
                    )
                ),
            ]
        )
        try await postListens(payload)
    }

    func submitScrobbles(_ scrobbles: [PendingScrobble]) async throws {
        guard !scrobbles.isEmpty else { return }
        let listenType = scrobbles.count == 1 ? "single" : "import"
        let items = scrobbles.map { item in
            SubmitListenItem(
                listenedAt: Int64(item.playedAt.timeIntervalSince1970),
                trackMetadata: SubmitTrackMetadata(
                    artistName: item.artistName,
                    trackName: item.trackName,
                    releaseName: item.releaseName,
                    additionalInfo: SubmitAdditionalInfo(
                        durationMs: item.durationMs,
                        isrc: item.isrc,
                        musicServiceName: item.source,
                        submissionClient: "Rewind iOS",
                        submissionClientVersion: "1.0",
                        artworkURL: item.artworkURL
                    )
                )
            )
        }
        let requestBody = SubmitListensRequest(listenType: listenType, payload: items)
        try await postListens(requestBody)
    }

    // MARK: - HTTP Core

    private func postListens(_ body: SubmitListensRequest) async throws {
        guard let token = apiToken, !token.isEmpty else {
            throw RewindAPIError.unauthorized
        }
        guard let url = buildURL(path: "/1/submit-listens") else {
            throw RewindAPIError.invalidBaseURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await executeRaw(request)
        guard (200..<300).contains(response.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw mapStatus(response.statusCode, body: text)
        }
    }

    private func get<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        authenticated: Bool = false,
        useETag: Bool = false
    ) async throws -> T {
        guard let url = buildURL(path: path, queryItems: queryItems) else {
            throw RewindAPIError.invalidBaseURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if useETag, let etag = etagCache[url] {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        if authenticated {
            guard let token = apiToken, !token.isEmpty else {
                throw RewindAPIError.unauthorized
            }
            request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await perform(request, allowNotModified: useETag)
    }

    /// Fetches an Inertia JSON endpoint, transparently handshaking `X-Inertia-Version` on 409.
    private func getInertia<T: Decodable>(
        path: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> T {
        guard let url = buildURL(path: path, queryItems: queryItems) else {
            throw RewindAPIError.invalidBaseURL
        }

        for attempt in 0..<2 {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("true", forHTTPHeaderField: "X-Inertia")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let version = inertiaVersion {
                request.setValue(version, forHTTPHeaderField: "X-Inertia-Version")
            }

            let (data, response) = try await executeRaw(request)
            if let versionHeader = response.value(forHTTPHeaderField: "X-Inertia-Version"), !versionHeader.isEmpty {
                inertiaVersion = versionHeader
            }

            if response.statusCode == 409, attempt == 0 {
                // Server returned current `X-Inertia-Version` header; retry once with the fresh version.
                continue
            }

            guard (200..<300).contains(response.statusCode) else {
                let text = String(data: data, encoding: .utf8) ?? ""
                throw mapStatus(response.statusCode, body: text)
            }

            do {
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                throw RewindAPIError.decodingError(error.localizedDescription)
            }
        }

        throw RewindAPIError.serverError(409, "Inertia version handshake failed")
    }

    private func perform<T: Decodable>(_ request: URLRequest, allowNotModified: Bool = false) async throws -> T {
        let (data, response) = try await executeRaw(request)
        if allowNotModified, response.statusCode == 304,
           let url = request.url, let cached = etagBodyCache[url]
        {
            do {
                return try JSONDecoder().decode(T.self, from: cached)
            } catch {
                throw RewindAPIError.decodingError(error.localizedDescription)
            }
        }
        guard (200..<300).contains(response.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw mapStatus(response.statusCode, body: text)
        }
        if let url = request.url, let etag = response.value(forHTTPHeaderField: "ETag") {
            etagCache[url] = etag
            etagBodyCache[url] = data
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw RewindAPIError.decodingError(error.localizedDescription)
        }
    }

    private func executeRaw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw RewindAPIError.networkError("Non-HTTP response")
            }
            return (data, http)
        } catch let error as RewindAPIError {
            throw error
        } catch {
            throw RewindAPIError.networkError(error.localizedDescription)
        }
    }

    private func buildURL(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components?.path = "/" + [basePath, cleanPath].filter { !$0.isEmpty }.joined(separator: "/")
        if !queryItems.isEmpty {
            components?.queryItems = queryItems
        }
        return components?.url
    }

    private func mapStatus(_ code: Int, body: String) -> RewindAPIError {
        switch code {
        case 401, 403: .unauthorized
        case 404: .notFound
        case 429: .rateLimited
        default: .serverError(code, body)
        }
    }
}
