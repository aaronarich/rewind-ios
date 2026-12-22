import Foundation
import Testing
@testable import Rewind

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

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

    nonisolated private static func queryInt(_ comps: URLComponents?, _ name: String) -> Int? {
        guard let items = comps?.queryItems else { return nil }
        for item in items where item.name == name {
            if let value = item.value, let parsed = Int(value) {
                return parsed
            }
        }
        return nil
    }

    @Test("SyncEngine uses /api/sync/listens cursor when available and stores cursor")
    func incrementalSyncCursorFlow() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: "tok_abc", session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        MockURLProtocol.handler = { @Sendable request in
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

        await engine.sync(username: "aaron", hasAPIToken: true, autoBackfill: false)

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

        MockURLProtocol.handler = { @Sendable request in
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

        await engine.sync(username: "aaron", hasAPIToken: true, autoBackfill: false)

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

        final class Captured: @unchecked Sendable {
            var authHeader: String?
            var path: String?
        }
        let captured = Captured()

        MockURLProtocol.handler = { @Sendable request in
            captured.authHeader = request.value(forHTTPHeaderField: "Authorization")
            captured.path = request.url?.path
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{\"status\":\"ok\"}".utf8))
        }

        let flushed = await engine.flushPendingScrobbles(hasAPIToken: true)
        #expect(flushed == 1)
        #expect(captured.path == "/1/submit-listens")
        #expect(captured.authHeader == "Token tok_abc")
        #expect(try await db.pendingScrobbleCount() == 0)
        #expect(try await db.totalListenCount() == 1)
    }

    @Test("On-demand unified stats and Inertia artist report cache in SQLite with 409 version handshake")
    func onDemandStatsAndArtistCaching() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: nil, session: session)
        let engine = SyncEngine(database: db, apiClient: client)

        final class Attempts: @unchecked Sendable {
            var artist = 0
            var stats = 0
        }
        let attempts = Attempts()

        MockURLProtocol.handler = { @Sendable request in
            let url = request.url!
            if url.path == "/api/users/aaron/stats" {
                attempts.stats += 1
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
                attempts.artist += 1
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

        let statsRequestsBefore = attempts.stats
        let fresh = await engine.refreshStats(username: "aaron", range: .all, limit: 10)
        #expect(fresh?.totalListens == 48_120)
        #expect(attempts.stats == statsRequestsBefore)
        _ = await engine.refreshStats(username: "aaron", range: .all, limit: 10, force: true)
        #expect(attempts.stats == statsRequestsBefore + 1)
        let cachedStats = await engine.cachedStats(range: .all, limit: 10)
        #expect(cachedStats?.totalListens == 48_120)

        let artist = await engine.fetchAndCacheArtistReport(username: "aaron", artist: "Radiohead", year: nil)
        #expect(attempts.artist == 2)
        #expect(artist?.summary.plays == 1200)
        let cachedArtist = await engine.cachedArtistReport(artist: "radiohead", year: nil)
        #expect(cachedArtist?.summary.plays == 1200)
        #expect(try await db.totalListenCount() == 1)
    }

    @Test("Automatic incremental backfill syncs past 4,000 tracks on unpatched public /recent API")
    func incrementalBackfillExceeds4000Tracks() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: nil, session: session)
        var fastConfig = SyncEngine.Configuration()
        fastConfig.publicBackfillDelay = .zero
        let engine = SyncEngine(database: db, apiClient: client, configuration: fastConfig)

        let totalTracks = 4_550
        let baseTimestamp: Int64 = 1_766_000_000

        MockURLProtocol.handler = { @Sendable request in
            let url = request.url!
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let page = Self.queryInt(comps, "page") ?? 1
            let limit = Self.queryInt(comps, "limit") ?? 100

            let start = (page - 1) * limit
            let end = min(start + limit, totalTracks)
            var items: [String] = []
            items.reserveCapacity(max(0, end - start))
            for idx in start..<end {
                let ts = Date(timeIntervalSince1970: TimeInterval(baseTimestamp - Int64(idx * 240)))
                let iso = RewindDateParser.isoString(from: ts)
                items.append("""
                {"artist":"Artist \(idx % 20)","track":"Track \(idx)","album":"Album \(idx % 10)","duration_ms":200000,"source":"spotify","played_at":"\(iso)"}
                """)
            }
            let json = """
            {"username":"aaron","page":\(page),"limit":\(limit),"total":\(totalTracks),"listens":[\(items.joined(separator: ","))]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }

        // Phase 1: Head sync grabs page 1 quickly without blocking.
        await engine.sync(username: "aaron", hasAPIToken: false, fullResync: false, autoBackfill: false)
        #expect(engine.status.syncedCount == 100)
        #expect(engine.status.totalRemoteCount == totalTracks)
        #expect(engine.status.isFullySynced == false)

        // Phase 2: Incremental backfill resumes in chunks and syncs ALL 4,550 listens past the old 4,000 cap.
        let chunk1 = await engine.runIncrementalBackfillBatch(username: "aaron", hasAPIToken: false, maxRequests: 20)
        #expect(chunk1 == 2_000)
        #expect(engine.status.syncedCount == 2_100)

        let chunk2 = await engine.runIncrementalBackfillBatch(username: "aaron", hasAPIToken: false, maxRequests: nil)
        #expect(chunk2 == 2_450)
        #expect(engine.status.syncedCount == totalTracks)
        #expect(engine.status.isFullySynced == true)
        #expect(try await db.totalListenCount() == totalTracks)
    }

    @Test("Public backfill compensates for page drift when new scrobbles arrive mid-backfill")
    func publicBackfillCompensatesPageDrift() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: nil, session: session)
        var fastConfig = SyncEngine.Configuration()
        fastConfig.publicBackfillDelay = .zero
        let engine = SyncEngine(database: db, apiClient: client, configuration: fastConfig)

        final class ServerState: @unchecked Sendable {
            var total = 350
        }
        let state = ServerState()
        let baseTs: Int64 = 1_766_000_000

        MockURLProtocol.handler = { @Sendable request in
            let url = request.url!
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let page = Self.queryInt(comps, "page") ?? 1
            let limit = Self.queryInt(comps, "limit") ?? 100
            let serverTotal = state.total

            let start = (page - 1) * limit
            let end = min(start + limit, serverTotal)
            var items: [String] = []
            for idx in start..<end {
                let itemNumber = serverTotal - idx
                let iso = RewindDateParser.isoString(from: Date(timeIntervalSince1970: TimeInterval(baseTs + Int64(itemNumber * 200))))
                items.append("""
                {"artist":"Artist","track":"Song \(itemNumber)","album":"LP","duration_ms":180000,"source":"spotify","played_at":"\(iso)"}
                """)
            }
            let json = """
            {"username":"aaron","page":\(page),"limit":\(limit),"total":\(serverTotal),"listens":[\(items.joined(separator: ","))]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }

        // Sync page 1 (items 350..251) and backfill page 2 (items 250..151).
        await engine.sync(username: "aaron", hasAPIToken: false, autoBackfill: false)
        _ = await engine.runIncrementalBackfillBatch(username: "aaron", hasAPIToken: false, maxRequests: 1)
        #expect(engine.status.syncedCount == 200)

        // Now 130 brand-new scrobbles arrive on the web server (items 351..480)!
        state.total = 480

        // Head sync catches all 130 new scrobbles across pages 1 and 2.
        await engine.sync(username: "aaron", hasAPIToken: false, autoBackfill: false)
        #expect(engine.status.syncedCount == 330)

        // Backfill resumes with drift compensation and collects the remaining oldest 150 items with zero gaps.
        _ = await engine.runIncrementalBackfillBatch(username: "aaron", hasAPIToken: false, maxRequests: nil)
        #expect(engine.status.syncedCount == 480)
        #expect(engine.status.isFullySynced == true)
    }

    @Test("Public backfill honors HTTP 429 Retry-After without failing or losing cursor")
    func publicBackfillHandles429Gracefully() async throws {
        let db = try RewindDatabase(path: ":memory:")
        let session = makeMockSession()
        let client = RewindAPIClient(baseURL: URL(string: "https://rewind.test")!, apiToken: nil, session: session)
        var fastConfig = SyncEngine.Configuration()
        fastConfig.publicBackfillDelay = .zero
        fastConfig.rateLimitBaseCooldown = 0.05
        let engine = SyncEngine(database: db, apiClient: client, configuration: fastConfig)

        final class ThrottleState: @unchecked Sendable {
            var throttledOnce = false
        }
        let state = ThrottleState()
        let total = 250
        let baseTs: Int64 = 1_766_000_000

        MockURLProtocol.handler = { @Sendable request in
            let url = request.url!
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let page = Self.queryInt(comps, "page") ?? 1

            if page == 2 && !state.throttledOnce {
                state.throttledOnce = true
                let resp = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "0.05"])!
                return (resp, Data())
            }

            let start = (page - 1) * 100
            let end = min(start + 100, total)
            var items: [String] = []
            for idx in start..<end {
                let iso = RewindDateParser.isoString(from: Date(timeIntervalSince1970: TimeInterval(baseTs - Int64(idx * 200))))
                items.append("""
                {"artist":"Artist","track":"Song \(idx)","album":"LP","duration_ms":180000,"source":"spotify","played_at":"\(iso)"}
                """)
            }
            let json = """
            {"username":"aaron","page":\(page),"limit":100,"total":\(total),"listens":[\(items.joined(separator: ","))]}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }

        await engine.sync(username: "aaron", hasAPIToken: false, autoBackfill: false)
        _ = await engine.runIncrementalBackfillBatch(username: "aaron", hasAPIToken: false, maxRequests: nil)
        #expect(state.throttledOnce == true)
        #expect(engine.status.syncedCount == total)
        #expect(engine.status.isFullySynced == true)
        #expect(engine.status.lastError == nil)
    }
}
