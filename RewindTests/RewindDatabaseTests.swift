import Foundation
import Testing
@testable import Rewind

@Suite("RewindDatabase SQLite Mirror Tests")
struct RewindDatabaseTests {
    private func makeInMemoryDB() throws -> RewindDatabase {
        try RewindDatabase(path: ":memory:")
    }

    @Test("Upserting listens deduplicates on (played_at, artist, track) and enriches remoteID")
    func deduplicationAndEnrichment() async throws {
        let db = try makeInMemoryDB()
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)

        try await db.upsertListens([
            ListenInsert(
                remoteID: nil,
                artistName: "Radiohead",
                trackName: "Weird Fishes/Arpeggi",
                releaseName: nil,
                durationMs: 318_000,
                isrc: nil,
                externalID: nil,
                source: "spotify",
                playedAt: t1,
                artworkURL: nil
            ),
        ])

        try await db.upsertListens([
            ListenInsert(
                remoteID: 42,
                artistName: "Radiohead",
                trackName: "Weird Fishes/Arpeggi",
                releaseName: "In Rainbows",
                durationMs: 318_000,
                isrc: "GBSTK0700004",
                externalID: "sp:123",
                source: "spotify",
                playedAt: t1,
                artworkURL: "https://i.scdn.co/image/ab67616d0000b273test"
            ),
        ])

        let count = try await db.totalListenCount()
        #expect(count == 1)

        let recent = try await db.recentListens(limit: 5)
        #expect(recent.count == 1)
        #expect(recent[0].remoteID == 42)
        #expect(recent[0].releaseName == "In Rainbows")
        #expect(recent[0].artworkURL == "https://i.scdn.co/image/ab67616d0000b273test")
    }

    @Test("Stats aggregation respects COLLATE NOCASE grouping and time ranges")
    func statsComputationAndRanges() async throws {
        let db = try makeInMemoryDB()
        let now = Date(timeIntervalSince1970: 1_770_000_000)

        try await db.upsertListens([
            ListenInsert(remoteID: 1, artistName: "Boards of Canada", trackName: "Roygbiv", releaseName: "MHTRTC", durationMs: 151_000, isrc: nil, externalID: nil, source: "spotify", playedAt: now.addingTimeInterval(-3600), artworkURL: nil),
            ListenInsert(remoteID: 2, artistName: "boards of canada", trackName: "roygbiv", releaseName: "MHTRTC", durationMs: 151_000, isrc: nil, externalID: nil, source: "apple_music", playedAt: now.addingTimeInterval(-7200), artworkURL: nil),
            ListenInsert(remoteID: 3, artistName: "Aphex Twin", trackName: "Xtal", releaseName: "SAW 85-92", durationMs: 294_000, isrc: nil, externalID: nil, source: "spotify", playedAt: now.addingTimeInterval(-40 * 86_400), artworkURL: nil),
        ])

        let stats7d = try await db.computeStats(range: .days7, limit: 10, now: now)
        #expect(stats7d.totalListens == 2)
        #expect(stats7d.uniqueArtists == 1)
        #expect(stats7d.uniqueTracks == 1)
        #expect(stats7d.totalListeningMs == 302_000)

        let statsAll = try await db.computeStats(range: .all, limit: 10, now: now)
        #expect(statsAll.totalListens == 3)
        #expect(statsAll.uniqueArtists == 2)
        #expect(statsAll.topArtists.first?.plays == 2)
    }

    @Test("Artist, album, and track drill-down reports and year filtering")
    func libraryDrillDownReports() async throws {
        let db = try makeInMemoryDB()
        let y2024 = RewindDateParser.parse("2024-06-15T12:00:00Z")!
        let y2026 = RewindDateParser.parse("2026-03-10T18:30:00Z")!

        try await db.upsertListens([
            ListenInsert(remoteID: 1, artistName: "Daft Punk", trackName: "Digital Love", releaseName: "Discovery", durationMs: 301_000, isrc: nil, externalID: nil, source: "spotify", playedAt: y2024, artworkURL: nil),
            ListenInsert(remoteID: 2, artistName: "Daft Punk", trackName: "Digital Love", releaseName: "Discovery", durationMs: 301_000, isrc: nil, externalID: nil, source: "spotify", playedAt: y2026, artworkURL: nil),
            ListenInsert(remoteID: 3, artistName: "Daft Punk", trackName: "Aerodynamic", releaseName: "Discovery", durationMs: 212_000, isrc: nil, externalID: nil, source: "apple_music", playedAt: y2026.addingTimeInterval(400), artworkURL: nil),
        ])

        let artistAll = try await db.artistReport(artist: "daft punk", year: nil)
        #expect(artistAll?.summary.plays == 3)
        #expect(artistAll?.years.map(\.year) == [2024, 2026])

        let artist2024 = try await db.artistReport(artist: "Daft Punk", year: 2024)
        #expect(artist2024?.summary.plays == 1)
        #expect(artist2024?.tracks.count == 1)

        let album = try await db.albumReport(artist: "Daft Punk", release: "Discovery")
        #expect(album?.summary.plays == 3)
        #expect(album?.tracks.first?.trackName == "Digital Love")

        let track = try await db.trackReport(artist: "Daft Punk", track: "Digital Love")
        #expect(track?.summary.plays == 2)
        #expect(track?.summary.durationMs == 301_000)
    }

    @Test("FTS5 search and HistoryPeriod filtering return instant accurate results")
    func ftsSearchAndPeriodFilter() async throws {
        let db = try makeInMemoryDB()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let jan = RewindDateParser.parse("2026-01-15T10:00:00Z")!
        let feb = RewindDateParser.parse("2026-02-20T14:00:00Z")!

        try await db.upsertListens([
            ListenInsert(remoteID: 1, artistName: "Khruangbin", trackName: "Friday Morning", releaseName: "Con Todo El Mundo", durationMs: 410_000, isrc: nil, externalID: nil, source: "spotify", playedAt: jan, artworkURL: nil),
            ListenInsert(remoteID: 2, artistName: "Four Tet", trackName: "Love Cry", releaseName: "There Is Love in You", durationMs: 553_000, isrc: nil, externalID: nil, source: "apple_music", playedAt: feb, artworkURL: nil),
        ])

        let results = try await db.searchLibrary("Khru")
        #expect(results.artists.count == 1)
        #expect(results.artists[0].artistName == "Khruangbin")
        #expect(results.tracks.count == 1)

        let janPage = try await db.historyPage(
            period: HistoryPeriod(year: 2026, month: 1, day: nil),
            calendar: calendar
        )
        #expect(janPage.total == 1)
        #expect(janPage.listens.first?.artistName == "Khruangbin")
    }

    @Test("Pending scrobble queue enqueues, deduplicates, and removes cleanly")
    func pendingScrobbleLifecycle() async throws {
        let db = try makeInMemoryDB()
        let playedAt = Date(timeIntervalSince1970: 1_760_000_000)
        let item = ListenInsert(
            remoteID: nil,
            artistName: "Nujabes",
            trackName: "Feather",
            releaseName: "Modal Soul",
            durationMs: 175_000,
            isrc: nil,
            externalID: "am:99",
            source: "apple_music",
            playedAt: playedAt,
            artworkURL: nil
        )

        let first = try await db.enqueueScrobble(item)
        let duplicate = try await db.enqueueScrobble(item)
        #expect(first == true)
        #expect(duplicate == false)

        let pending = try await db.fetchPendingScrobbles()
        #expect(pending.count == 1)
        try await db.removePendingScrobbles(ids: pending.map(\.id))
        #expect(try await db.pendingScrobbleCount() == 0)
    }

    @Test("Fast RewindDateParser handles UTC, fractional seconds, offsets, SQLite format, and round-trips")
    func fastDateParserRoundTrip() throws {
        let utc = try #require(RewindDateParser.parse("2026-12-21T14:30:45Z"))
        #expect(RewindDateParser.isoString(from: utc) == "2026-12-21T14:30:45Z")

        let frac = try #require(RewindDateParser.parse("2024-02-29T23:59:59.500Z"))
        #expect(abs(frac.timeIntervalSince1970 - (RewindDateParser.parse("2024-02-29T23:59:59Z")!.timeIntervalSince1970 + 0.5)) < 0.001)

        let offset = try #require(RewindDateParser.parse("2026-06-15T12:00:00+02:00"))
        #expect(RewindDateParser.isoString(from: offset) == "2026-06-15T10:00:00Z")

        let negativeOffset = try #require(RewindDateParser.parse("2026-06-15T05:00:00-05:00"))
        #expect(RewindDateParser.isoString(from: negativeOffset) == "2026-06-15T10:00:00Z")

        let sqliteSpace = try #require(RewindDateParser.parse("2026-01-01 00:00:00"))
        #expect(RewindDateParser.isoString(from: sqliteSpace) == "2026-01-01T00:00:00Z")

        #expect(RewindDateParser.parse("not-a-date") == nil)
        #expect(RewindDateParser.parse("") == nil)
    }

    @Test("Re-upserting identical listens is a no-op so FTS5 triggers are skipped")
    func upsertNoOpGuard() async throws {
        let db = try makeInMemoryDB()
        let item = ListenInsert(
            remoteID: 10,
            artistName: "Four Tet",
            trackName: "Love Cry",
            releaseName: "There Is Love in You",
            durationMs: 553_000,
            isrc: "GB123",
            externalID: "sp:1",
            source: "spotify",
            playedAt: Date(timeIntervalSince1970: 1_766_000_000),
            artworkURL: "https://img.test/a.jpg"
        )
        let firstChanges = try await db.upsertListens([item])
        let secondChanges = try await db.upsertListens([item])
        #expect(firstChanges == 1)
        #expect(secondChanges == 0)
    }

    @Test("Keyset history pagination walks pages without overlap and supports local range browse")
    func keysetHistoryAndRangeBrowse() async throws {
        let db = try makeInMemoryDB()
        let now = Date(timeIntervalSince1970: 1_770_000_000)
        var inserts: [ListenInsert] = []
        for idx in 0..<25 {
            inserts.append(ListenInsert(
                remoteID: Int64(idx + 1),
                artistName: idx < 5 ? "Recent Artist" : "Older Artist",
                trackName: "Track \(idx)",
                releaseName: "Album \(idx / 5)",
                durationMs: 200_000,
                isrc: nil,
                externalID: nil,
                source: "spotify",
                playedAt: now.addingTimeInterval(idx < 5 ? -Double(idx * 3600) : -Double(40 + idx) * 86_400),
                artworkURL: nil
            ))
        }
        try await db.upsertListens(inserts)

        let page1 = try await db.historyPage(limit: 10, includeTotal: true)
        #expect(page1.total == 25)
        #expect(page1.listens.count == 10)

        let last1 = try #require(page1.listens.last)
        let page2 = try await db.historyPage(
            limit: 10,
            before: (playedAt: last1.playedAt, localID: last1.localID),
            includeTotal: false
        )
        #expect(page2.total == -1)
        #expect(page2.listens.count == 10)
        #expect(Set(page1.listens.map(\.id)).isDisjoint(with: Set(page2.listens.map(\.id))))

        let recent7d = try await db.browseArtists(sort: .plays, range: .days7, limit: 10, now: now)
        #expect(recent7d.count == 1)
        #expect(recent7d.first?.artistName == "Recent Artist")
    }
}
