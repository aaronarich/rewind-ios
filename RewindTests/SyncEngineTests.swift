import Foundation
import Testing
@testable import Rewind

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("SyncEngine & API Client Tests", .serialized)
@MainActor
struct SyncEngineTests {
    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("SyncEngine uses /api/sync/listens cursor when available and stores cursor")
    func incrementalSyncCursorFlow() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: "tok_abc", session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        MockURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/sync/listens" {
                let json = """
                {
                  "username": "aaron",
                  "total": 2,
                  "next_after_id": 102,
                  "has_more": false,
                  "server_time": "2026-12-21T14:00:00Z",
                  "listens": [
                    {
                      "id": 101,
                      "artist_name": "Radiohead",
                      "track_name": "Nude",
                      "release_name": "In Rainbows",
                      "duration_ms": 255000,
                      "source": "spotify",
                      "played_at": "2026-12-20T12:00:00Z"
                    },
                    {
                      "id": 102,
                      "artist_name": "Aphex Twin",
                      "track_name": "Xtal",
                      "release_name": "SAW 85-92",
                      "duration_ms": 294000,
                      "source": "apple_music",
                      "played_at": "2026-12-21T12:00:00Z"
                    }
                  ]
                }
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(json.utf8))
            }
            let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }

        await engine.sync(username: "aaron", hasAPIToken: true)

        #expect(engine.status.usesSyncEndpoint == true)
        #expect(engine.status.syncedCount == 2)
        #expect(try await db.syncValue(for: "last_remote_id") == "102")
    }

    @Test("SyncEngine automatically falls back to /api/users/{username}/recent on 404")
    func automaticPublicRecentFallback() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: "tok_abc", session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        MockURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/sync/listens" {
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
            }
            if url.path == "/api/users/aaron/recent" {
                let json = """
                {
                  "username": "aaron",
                  "page": 1,
                  "limit": 100,
                  "total": 1,
                  "listens": [
                    {
                      "artist": "Boards of Canada",
                      "track": "Roygbiv",
                      "album": "MHTRTC",
                      "duration_ms": 151000,
                      "source": "spotify",
                      "played_at": "2026-12-21T13:00:00Z"
                    }
                  ]
                }
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await engine.sync(username: "aaron", hasAPIToken: true)

        #expect(engine.status.usesSyncEndpoint == false)
        #expect(engine.status.syncedCount == 1)
    }

    @Test("SyncEngine flushes queued Apple Music scrobbles to POST /1/submit-listens")
    func flushPendingScrobblesToListenBrainz() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: "tok_abc", session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        try await db.enqueueScrobble(ListenInsert(
            remoteID: nil,
            artistName: "Frank Ocean",
            trackName: "Nights",
            releaseName: "Blonde",
            durationMs: 307_000,
            isrc: nil,
            externalID: "am:77",
            source: "apple_music",
            playedAt: Date(timeIntervalSince1970: 1_766_300_000),
            artworkURL: nil
        ))

        var receivedAuthHeader: String?
        var receivedPath: String?

        MockURLProtocol.handler = { request in
            receivedAuthHeader = request.value(forHTTPHeaderField: "Authorization")
            receivedPath = request.url?.path
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{\"status\":\"ok\"}".utf8))
        }

        let flushed = await engine.flushPendingScrobbles(hasAPIToken: true)
        #expect(flushed == 1)
        #expect(receivedPath == "/1/submit-listens")
        #expect(receivedAuthHeader == "Token tok_abc")
        #expect(try await db.pendingScrobbleCount() == 0)
        #expect(try await db.totalListenCount() == 1)
    }

    @Test("On-demand unified stats and Inertia artist report cache in SQLite with 409 version handshake")
    func onDemandStatsAndArtistCaching() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: nil, session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        var artistAttempts = 0
        var statsAttempts = 0
        MockURLProtocol.handler = { request in
            let url = request.url!
            if url.path == "/api/users/aaron/stats" {
                statsAttempts += 1
                let json = """
                {
                  "username": "aaron",
                  "stats": {
                    "range": "all",
                    "total_listens": 48120,
                    "unique_artists": 1420,
                    "unique_tracks": 9210,
                    "total_listening_ms": 9876543210,
                    "top_artists": [{ "artist": "Radiohead", "plays": 1200 }],
                    "top_tracks": [{ "artist": "Radiohead", "track": "Nude", "album": "In Rainbows", "plays": 180 }],
                    "top_albums": [{ "artist": "Radiohead", "album": "In Rainbows", "plays": 540 }]
                  }
                }
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"abc\""])!
                return (resp, Data(json.utf8))
            }
            if url.path == "/user/aaron/artist" {
                artistAttempts += 1
                if request.value(forHTTPHeaderField: "X-Inertia-Version") != "v123" {
                    let resp = HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: ["X-Inertia-Version": "v123"])!
                    return (resp, Data())
                }
                let json = """
                {
                  "component": "Artist",
                  "props": {
                    "artist": "Radiohead",
                    "year": null,
                    "report": {
                      "summary": {
                        "plays": 1200,
                        "tracks": 88,
                        "albums": 10,
                        "listening_ms": 288000000,
                        "duration_ms": null,
                        "artwork_url": null,
                        "first_played_at": "2019-01-01T00:00:00Z",
                        "last_played_at": "2026-12-20T00:00:00Z"
                      },
                      "tracks": [{ "track_name": "Nude", "release_name": "In Rainbows", "artwork_url": null, "duration_ms": 255000, "plays": 180 }],
                      "albums": [{ "artist_name": "Radiohead", "release_name": "In Rainbows", "artwork_url": null, "plays": 540 }],
                      "years": [{ "year": "2024", "plays": 400 }, { "year": "2026", "plays": 800 }],
                      "recent": [{ "id": 999, "artist_name": "Radiohead", "track_name": "Nude", "release_name": "In Rainbows", "duration_ms": 255000, "source": "spotify", "artwork_url": null, "played_at": "2026-12-20T00:00:00Z" }]
                    }
                  }
                }
                """
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["X-Inertia-Version": "v123"])!
                return (resp, Data(json.utf8))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let stats = await engine.refreshStats(username: "aaron", range: .all, limit: 10)
        #expect(stats?.totalListens == 48_120)

        // A non-forced reload within the freshness window is served from SQLite, not the network.
        let statsRequestsBefore = statsAttempts
        let fresh = await engine.refreshStats(username: "aaron", range: .all, limit: 10)
        #expect(fresh?.totalListens == 48_120)
        #expect(statsAttempts == statsRequestsBefore)
        // Pull-to-refresh forces a real request.
        _ = await engine.refreshStats(username: "aaron", range: .all, limit: 10, force: true)
        #expect(statsAttempts == statsRequestsBefore + 1)
        let cachedStats = await engine.cachedStats(range: .all, limit: 10)
        #expect(cachedStats?.totalListens == 48_120)

        let artist = await engine.fetchAndCacheArtistReport(username: "aaron", artist: "Radiohead", year: nil)
        #expect(artistAttempts == 2)
        #expect(artist?.summary.plays == 1200)
        let cachedArtist = await engine.cachedArtistReport(artist: "radiohead", year: nil)
        #expect(cachedArtist?.summary.plays == 1200)
        #expect(try await db.totalListenCount() == 1)
    }
}
