import Foundation

/// Actor-isolated local SQLite mirror of a Rewind listening library.
/// Uses WAL mode, `COLLATE NOCASE` covering indexes matching `aaronarich/rewind`,
/// and an FTS5 virtual table for sub-millisecond offline search across 100k+ scrobbles.
actor RewindDatabase {
    private let connection: SQLiteConnection

    init(path: String) throws {
        self.connection = try SQLiteConnection(path: path)
        try Self.migrate(connection)
    }

    static func defaultDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = appSupport.appendingPathComponent("Rewind", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("rewind_mirror.sqlite")
    }

    private static func migrate(_ db: SQLiteConnection) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS listens (
                local_id INTEGER PRIMARY KEY AUTOINCREMENT,
                remote_id INTEGER UNIQUE,
                artist_name TEXT NOT NULL,
                track_name TEXT NOT NULL,
                release_name TEXT,
                duration_ms INTEGER,
                isrc TEXT,
                external_id TEXT,
                source TEXT NOT NULL,
                played_at INTEGER NOT NULL,
                played_at_iso TEXT NOT NULL,
                artwork_url TEXT,
                UNIQUE(played_at, artist_name, track_name)
            );

            CREATE INDEX IF NOT EXISTS idx_listens_played_at
                ON listens(played_at DESC, local_id DESC);

            CREATE INDEX IF NOT EXISTS idx_listens_artist_track_nocase
                ON listens(artist_name COLLATE NOCASE, track_name COLLATE NOCASE, played_at DESC);

            CREATE INDEX IF NOT EXISTS idx_listens_artist_release_nocase
                ON listens(artist_name COLLATE NOCASE, release_name COLLATE NOCASE, played_at DESC);

            CREATE INDEX IF NOT EXISTS idx_listens_artist_played_at
                ON listens(artist_name COLLATE NOCASE, played_at DESC);

            CREATE VIRTUAL TABLE IF NOT EXISTS listens_fts USING fts5(
                artist_name,
                track_name,
                release_name,
                content='listens',
                content_rowid='local_id',
                tokenize='unicode61 remove_diacritics 2'
            );

            CREATE TRIGGER IF NOT EXISTS listens_ai AFTER INSERT ON listens BEGIN
                INSERT INTO listens_fts(rowid, artist_name, track_name, release_name)
                VALUES (new.local_id, new.artist_name, new.track_name, COALESCE(new.release_name, ''));
            END;

            CREATE TRIGGER IF NOT EXISTS listens_ad AFTER DELETE ON listens BEGIN
                INSERT INTO listens_fts(listens_fts, rowid, artist_name, track_name, release_name)
                VALUES ('delete', old.local_id, old.artist_name, old.track_name, COALESCE(old.release_name, ''));
            END;

            CREATE TRIGGER IF NOT EXISTS listens_au AFTER UPDATE ON listens BEGIN
                INSERT INTO listens_fts(listens_fts, rowid, artist_name, track_name, release_name)
                VALUES ('delete', old.local_id, old.artist_name, old.track_name, COALESCE(old.release_name, ''));
                INSERT INTO listens_fts(rowid, artist_name, track_name, release_name)
                VALUES (new.local_id, new.artist_name, new.track_name, COALESCE(new.release_name, ''));
            END;

            CREATE TABLE IF NOT EXISTS pending_scrobbles (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                artist_name TEXT NOT NULL,
                track_name TEXT NOT NULL,
                release_name TEXT,
                duration_ms INTEGER,
                isrc TEXT,
                external_id TEXT,
                source TEXT NOT NULL,
                artwork_url TEXT,
                played_at INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                retry_count INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                UNIQUE(played_at, artist_name, track_name)
            );

            CREATE TABLE IF NOT EXISTS apple_music_snapshots (
                persistent_id TEXT PRIMARY KEY,
                artist_name TEXT NOT NULL,
                track_name TEXT NOT NULL,
                release_name TEXT,
                play_count INTEGER NOT NULL,
                last_played_at INTEGER
            );

            CREATE TABLE IF NOT EXISTS seen_catalog_plays (
                fingerprint TEXT PRIMARY KEY,
                seen_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS sync_state (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS cached_reports (
                cache_key TEXT PRIMARY KEY,
                payload TEXT NOT NULL,
                updated_at INTEGER NOT NULL
            );
            """)
    }

    // MARK: - Writes & Sync State

    @discardableResult
    func upsertListens(_ items: [ListenInsert]) throws -> Int {
        guard !items.isEmpty else { return 0 }
        return try connection.transaction {
            let sql = """
                INSERT INTO listens (
                    remote_id, artist_name, track_name, release_name, duration_ms,
                    isrc, external_id, source, played_at, played_at_iso, artwork_url
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(played_at, artist_name, track_name) DO UPDATE SET
                    remote_id = COALESCE(excluded.remote_id, listens.remote_id),
                    release_name = COALESCE(excluded.release_name, listens.release_name),
                    duration_ms = COALESCE(excluded.duration_ms, listens.duration_ms),
                    isrc = COALESCE(excluded.isrc, listens.isrc),
                    external_id = COALESCE(excluded.external_id, listens.external_id),
                    artwork_url = COALESCE(excluded.artwork_url, listens.artwork_url)
                WHERE (excluded.remote_id IS NOT NULL AND listens.remote_id IS NULL)
                   OR (excluded.release_name IS NOT NULL AND listens.release_name IS NULL)
                   OR (excluded.duration_ms IS NOT NULL AND listens.duration_ms IS NULL)
                   OR (excluded.isrc IS NOT NULL AND listens.isrc IS NULL)
                   OR (excluded.external_id IS NOT NULL AND listens.external_id IS NULL)
                   OR (excluded.artwork_url IS NOT NULL AND listens.artwork_url IS NULL)
                """
            let rows: [[SQLiteValue]] = items.map { item in
                let ts = Int64(item.playedAt.timeIntervalSince1970)
                let iso = RewindDateParser.isoString(from: item.playedAt)
                return [
                    item.remoteID.map(SQLiteValue.int64) ?? .null,
                    .text(item.artistName),
                    .text(item.trackName),
                    item.releaseName.map(SQLiteValue.text) ?? .null,
                    item.durationMs.map(SQLiteValue.int64) ?? .null,
                    item.isrc.map(SQLiteValue.text) ?? .null,
                    item.externalID.map(SQLiteValue.text) ?? .null,
                    .text(item.source),
                    .int64(ts),
                    .text(iso),
                    item.artworkURL.map(SQLiteValue.text) ?? .null,
                ]
            }
            return try connection.runBatch(sql, rows: rows)
        }
    }

    func deleteListen(localID: Int64) throws {
        try connection.run("DELETE FROM listens WHERE local_id = ?", bindings: [.int64(localID)])
    }

    func clearLibrary() throws {
        try connection.transaction {
            try connection.run("DELETE FROM listens")
            try connection.run("DELETE FROM cached_reports")
            try connection.run("""
                DELETE FROM sync_state WHERE key IN (
                    'last_remote_id', 'last_sync_at', 'total_remote_count', 'server_supports_sync_api',
                    'recent_pages_loaded', 'backfill_next_page', 'backfill_anchor_total',
                    'backfill_complete', 'backfill_retry_after'
                )
                """)
        }
    }

    // MARK: - On-Demand Report Cache (Unified Server Stats + Artist/Album/Track Pages)

    func saveCachedReport<T: Encodable>(_ value: T, forKey key: String, now: Date = .now) throws {
        let data = try JSONEncoder().encode(value)
        guard let json = String(data: data, encoding: .utf8) else { return }
        try connection.run(
            """
            INSERT INTO cached_reports (cache_key, payload, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(cache_key) DO UPDATE SET
                payload = excluded.payload,
                updated_at = excluded.updated_at
            """,
            bindings: [.text(key), .text(json), .int64(Int64(now.timeIntervalSince1970))]
        )
    }

    func loadCachedReport<T: Decodable>(_ type: T.Type, forKey key: String) throws -> T? {
        let json = try connection.queryOne(
            "SELECT payload FROM cached_reports WHERE cache_key = ?",
            bindings: [.text(key)]
        ) { $0.string(0) }
        guard let json else { return nil }
        return try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func cachedReportCount() throws -> Int {
        try connection.queryOne("SELECT COUNT(*) FROM cached_reports") { $0.int(0) } ?? 0
    }

    func syncValue(for key: String) throws -> String? {
        try connection.queryOne("SELECT value FROM sync_state WHERE key = ?", bindings: [.text(key)]) {
            $0.string(0)
        }
    }

    func setSyncValue(_ value: String?, for key: String) throws {
        if let value {
            try connection.run(
                "INSERT INTO sync_state (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                bindings: [.text(key), .text(value)]
            )
        } else {
            try connection.run("DELETE FROM sync_state WHERE key = ?", bindings: [.text(key)])
        }
    }

    func totalListenCount() throws -> Int {
        try connection.queryOne("SELECT COUNT(*) FROM listens") { $0.int(0) } ?? 0
    }

    func latestPlayedAt() throws -> Date? {
        try connection.queryOne("SELECT MAX(played_at) FROM listens") { row in
            row.optionalInt64(0).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        } ?? nil
    }

    func firstPlayedAt() throws -> Date? {
        try connection.queryOne("SELECT MIN(played_at) FROM listens") { row in
            row.optionalInt64(0).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        } ?? nil
    }

    // MARK: - Overview Stats (matching `src/actions/stats.rs`)

    func computeStats(range: StatsRange, limit: Int = 10, now: Date = .now) throws -> ListeningStats {
        if let since = range.sinceTimestamp(now: now) {
            let rangeBindings: [SQLiteValue] = [.int64(since)]
            let totals = try connection.queryOne(
                """
                SELECT COUNT(*) AS total_listens,
                       COUNT(DISTINCT artist_name COLLATE NOCASE) AS unique_artists,
                       COUNT(DISTINCT lower(artist_name) || char(0) || lower(track_name)) AS unique_tracks,
                       COALESCE(SUM(duration_ms), 0) AS total_listening_ms
                FROM listens
                WHERE played_at >= ?
                """,
                bindings: rangeBindings
            ) { row in
                (row.int(0), row.int(1), row.int(2), row.int64(3))
            } ?? (0, 0, 0, 0)

            // Unary `+` keeps SQLite on `idx_listens_played_at` for recent windows instead of scanning every artist.
            let topArtists = try connection.query(
                """
                SELECT artist_name,
                       COUNT(*) AS plays,
                       MAX(artwork_url) AS artwork_url
                FROM listens
                WHERE played_at >= ?
                GROUP BY +artist_name COLLATE NOCASE
                ORDER BY plays DESC, artist_name COLLATE NOCASE ASC
                LIMIT ?
                """,
                bindings: rangeBindings + [.int64(Int64(limit))]
            ) { row in
                RankedArtist(
                    artistName: row.string(0),
                    plays: row.int(1),
                    artworkURL: row.optionalString(2)
                )
            }

            let topTracks = try connection.query(
                """
                SELECT artist_name,
                       track_name,
                       MAX(release_name) AS release_name,
                       MAX(artwork_url) AS artwork_url,
                       MAX(duration_ms) AS duration_ms,
                       COUNT(*) AS plays
                FROM listens
                WHERE played_at >= ?
                GROUP BY +artist_name COLLATE NOCASE, +track_name COLLATE NOCASE
                ORDER BY plays DESC, track_name COLLATE NOCASE ASC
                LIMIT ?
                """,
                bindings: rangeBindings + [.int64(Int64(limit))]
            ) { row in
                RankedTrack(
                    artistName: row.string(0),
                    trackName: row.string(1),
                    releaseName: row.optionalString(2),
                    artworkURL: row.optionalString(3),
                    durationMs: row.optionalInt64(4),
                    plays: row.int(5)
                )
            }

            let topAlbums = try connection.query(
                """
                SELECT artist_name,
                       release_name,
                       MAX(artwork_url) AS artwork_url,
                       COUNT(*) AS plays
                FROM listens
                WHERE played_at >= ? AND release_name IS NOT NULL AND release_name != ''
                GROUP BY +artist_name COLLATE NOCASE, +release_name COLLATE NOCASE
                ORDER BY plays DESC, release_name COLLATE NOCASE ASC
                LIMIT ?
                """,
                bindings: rangeBindings + [.int64(Int64(limit))]
            ) { row in
                RankedAlbum(
                    artistName: row.string(0),
                    releaseName: row.string(1),
                    artworkURL: row.optionalString(2),
                    plays: row.int(3)
                )
            }

            return ListeningStats(
                range: range,
                totalListens: totals.0,
                uniqueArtists: totals.1,
                uniqueTracks: totals.2,
                totalListeningMs: totals.3,
                topArtists: topArtists,
                topTracks: topTracks,
                topAlbums: topAlbums
            )
        }

        // All-time charts rank from COLLATE NOCASE covering indexes first, then look up artwork only for winners.
        let totals = try connection.queryOne(
            """
            SELECT (SELECT COUNT(*) FROM listens) AS total_listens,
                   (SELECT COUNT(*) FROM (SELECT 1 FROM listens GROUP BY artist_name COLLATE NOCASE)) AS unique_artists,
                   (SELECT COUNT(*) FROM (SELECT 1 FROM listens GROUP BY artist_name COLLATE NOCASE, track_name COLLATE NOCASE)) AS unique_tracks,
                   (SELECT COALESCE(SUM(duration_ms), 0) FROM listens) AS total_listening_ms
            """
        ) { row in
            (row.int(0), row.int(1), row.int(2), row.int64(3))
        } ?? (0, 0, 0, 0)

        let topArtists = try connection.query(
            """
            WITH top AS (
                SELECT artist_name, COUNT(*) AS plays
                FROM listens
                GROUP BY artist_name COLLATE NOCASE
                ORDER BY plays DESC, artist_name COLLATE NOCASE ASC
                LIMIT ?
            )
            SELECT top.artist_name,
                   top.plays,
                   (SELECT artwork_url FROM listens INDEXED BY idx_listens_artist_played_at
                    WHERE artist_name = top.artist_name COLLATE NOCASE AND artwork_url IS NOT NULL
                    ORDER BY played_at DESC LIMIT 1) AS artwork_url
            FROM top
            ORDER BY top.plays DESC, top.artist_name COLLATE NOCASE ASC
            """,
            bindings: [.int64(Int64(limit))]
        ) { row in
            RankedArtist(
                artistName: row.string(0),
                plays: row.int(1),
                artworkURL: row.optionalString(2)
            )
        }

        let topTracks = try connection.query(
            """
            WITH top AS (
                SELECT artist_name, track_name, COUNT(*) AS plays
                FROM listens
                GROUP BY artist_name COLLATE NOCASE, track_name COLLATE NOCASE
                ORDER BY plays DESC, track_name COLLATE NOCASE ASC
                LIMIT ?
            )
            SELECT top.artist_name,
                   top.track_name,
                   (SELECT MAX(release_name) FROM listens
                    WHERE artist_name = top.artist_name COLLATE NOCASE AND track_name = top.track_name COLLATE NOCASE) AS release_name,
                   (SELECT MAX(artwork_url) FROM listens
                    WHERE artist_name = top.artist_name COLLATE NOCASE AND track_name = top.track_name COLLATE NOCASE) AS artwork_url,
                   (SELECT MAX(duration_ms) FROM listens
                    WHERE artist_name = top.artist_name COLLATE NOCASE AND track_name = top.track_name COLLATE NOCASE) AS duration_ms,
                   top.plays
            FROM top
            ORDER BY top.plays DESC, top.track_name COLLATE NOCASE ASC
            """,
            bindings: [.int64(Int64(limit))]
        ) { row in
            RankedTrack(
                artistName: row.string(0),
                trackName: row.string(1),
                releaseName: row.optionalString(2),
                artworkURL: row.optionalString(3),
                durationMs: row.optionalInt64(4),
                plays: row.int(5)
            )
        }

        let topAlbums = try connection.query(
            """
            WITH top AS (
                SELECT artist_name, release_name, COUNT(*) AS plays
                FROM listens
                WHERE release_name IS NOT NULL AND release_name != ''
                GROUP BY artist_name COLLATE NOCASE, release_name COLLATE NOCASE
                ORDER BY plays DESC, release_name COLLATE NOCASE ASC
                LIMIT ?
            )
            SELECT top.artist_name,
                   top.release_name,
                   (SELECT MAX(artwork_url) FROM listens
                    WHERE artist_name = top.artist_name COLLATE NOCASE AND release_name = top.release_name COLLATE NOCASE) AS artwork_url,
                   top.plays
            FROM top
            ORDER BY top.plays DESC, top.release_name COLLATE NOCASE ASC
            """,
            bindings: [.int64(Int64(limit))]
        ) { row in
            RankedAlbum(
                artistName: row.string(0),
                releaseName: row.string(1),
                artworkURL: row.optionalString(2),
                plays: row.int(3)
            )
        }

        return ListeningStats(
            range: range,
            totalListens: totals.0,
            uniqueArtists: totals.1,
            uniqueTracks: totals.2,
            totalListeningMs: totals.3,
            topArtists: topArtists,
            topTracks: topTracks,
            topAlbums: topAlbums
        )
    }

    func recentListens(limit: Int = 25, offset: Int = 0) throws -> [Listen] {
        try connection.query(
            """
            SELECT local_id, remote_id, artist_name, track_name, release_name,
                   duration_ms, isrc, external_id, source, played_at, artwork_url
            FROM listens
            ORDER BY played_at DESC, local_id DESC
            LIMIT ? OFFSET ?
            """,
            bindings: [.int64(Int64(limit)), .int64(Int64(offset))]
        ) { Self.mapListen($0) }
    }

    // MARK: - Library Browse Lists

    enum LibrarySort: String, CaseIterable, Identifiable, Sendable {
        case plays
        case recent
        case alphabetical

        var id: String { rawValue }

        var label: String {
            switch self {
            case .plays: "Most played"
            case .recent: "Recent"
            case .alphabetical: "A–Z"
            }
        }
    }

    func browseArtists(
        sort: LibrarySort = .plays,
        range: StatsRange = .all,
        limit: Int = 100,
        offset: Int = 0,
        now: Date = .now
    ) throws -> [RankedArtist] {
        let since = range.sinceTimestamp(now: now)
        let orderClause = switch sort {
        case .plays: "plays DESC, artist_name COLLATE NOCASE ASC"
        case .recent: "last_played DESC, plays DESC"
        case .alphabetical: "artist_name COLLATE NOCASE ASC"
        }
        let whereClause = since == nil ? "" : "WHERE played_at >= ?"
        let groupPrefix = since == nil ? "" : "+"
        let rangeBindings: [SQLiteValue] = since.map { [.int64($0)] } ?? []
        return try connection.query(
            """
            WITH grouped AS (
                SELECT artist_name, COUNT(*) AS plays, MAX(played_at) AS last_played
                FROM listens
                \(whereClause)
                GROUP BY \(groupPrefix)artist_name COLLATE NOCASE
                ORDER BY \(orderClause)
                LIMIT ? OFFSET ?
            )
            SELECT grouped.artist_name,
                   grouped.plays,
                   (SELECT artwork_url FROM listens INDEXED BY idx_listens_artist_played_at
                    WHERE artist_name = grouped.artist_name COLLATE NOCASE AND artwork_url IS NOT NULL
                    ORDER BY played_at DESC LIMIT 1) AS artwork_url
            FROM grouped
            ORDER BY \(orderClause)
            """,
            bindings: rangeBindings + [.int64(Int64(limit)), .int64(Int64(offset))]
        ) { row in
            RankedArtist(artistName: row.string(0), plays: row.int(1), artworkURL: row.optionalString(2))
        }
    }

    func browseAlbums(
        sort: LibrarySort = .plays,
        range: StatsRange = .all,
        limit: Int = 100,
        offset: Int = 0,
        now: Date = .now
    ) throws -> [RankedAlbum] {
        let since = range.sinceTimestamp(now: now)
        let orderClause = switch sort {
        case .plays: "plays DESC, release_name COLLATE NOCASE ASC"
        case .recent: "last_played DESC, plays DESC"
        case .alphabetical: "release_name COLLATE NOCASE ASC"
        }
        let whereClause = since == nil
            ? "WHERE release_name IS NOT NULL AND release_name != ''"
            : "WHERE played_at >= ? AND release_name IS NOT NULL AND release_name != ''"
        let groupPrefix = since == nil ? "" : "+"
        let rangeBindings: [SQLiteValue] = since.map { [.int64($0)] } ?? []
        return try connection.query(
            """
            WITH grouped AS (
                SELECT artist_name, release_name, COUNT(*) AS plays, MAX(played_at) AS last_played
                FROM listens
                \(whereClause)
                GROUP BY \(groupPrefix)artist_name COLLATE NOCASE, \(groupPrefix)release_name COLLATE NOCASE
                ORDER BY \(orderClause)
                LIMIT ? OFFSET ?
            )
            SELECT grouped.artist_name,
                   grouped.release_name,
                   (SELECT MAX(artwork_url) FROM listens
                    WHERE artist_name = grouped.artist_name COLLATE NOCASE
                      AND release_name = grouped.release_name COLLATE NOCASE) AS artwork_url,
                   grouped.plays
            FROM grouped
            ORDER BY \(orderClause)
            """,
            bindings: rangeBindings + [.int64(Int64(limit)), .int64(Int64(offset))]
        ) { row in
            RankedAlbum(
                artistName: row.string(0),
                releaseName: row.string(1),
                artworkURL: row.optionalString(2),
                plays: row.int(3)
            )
        }
    }

    func browseTracks(
        sort: LibrarySort = .plays,
        range: StatsRange = .all,
        limit: Int = 100,
        offset: Int = 0,
        now: Date = .now
    ) throws -> [RankedTrack] {
        let since = range.sinceTimestamp(now: now)
        let orderClause = switch sort {
        case .plays: "plays DESC, track_name COLLATE NOCASE ASC"
        case .recent: "last_played DESC, plays DESC"
        case .alphabetical: "track_name COLLATE NOCASE ASC"
        }
        let whereClause = since == nil ? "" : "WHERE played_at >= ?"
        let groupPrefix = since == nil ? "" : "+"
        let rangeBindings: [SQLiteValue] = since.map { [.int64($0)] } ?? []
        return try connection.query(
            """
            WITH grouped AS (
                SELECT artist_name, track_name, COUNT(*) AS plays, MAX(played_at) AS last_played
                FROM listens
                \(whereClause)
                GROUP BY \(groupPrefix)artist_name COLLATE NOCASE, \(groupPrefix)track_name COLLATE NOCASE
                ORDER BY \(orderClause)
                LIMIT ? OFFSET ?
            )
            SELECT grouped.artist_name,
                   grouped.track_name,
                   (SELECT MAX(release_name) FROM listens
                    WHERE artist_name = grouped.artist_name COLLATE NOCASE
                      AND track_name = grouped.track_name COLLATE NOCASE) AS release_name,
                   (SELECT MAX(artwork_url) FROM listens
                    WHERE artist_name = grouped.artist_name COLLATE NOCASE
                      AND track_name = grouped.track_name COLLATE NOCASE) AS artwork_url,
                   (SELECT MAX(duration_ms) FROM listens
                    WHERE artist_name = grouped.artist_name COLLATE NOCASE
                      AND track_name = grouped.track_name COLLATE NOCASE) AS duration_ms,
                   grouped.plays
            FROM grouped
            ORDER BY \(orderClause)
            """,
            bindings: rangeBindings + [.int64(Int64(limit)), .int64(Int64(offset))]
        ) { row in
            RankedTrack(
                artistName: row.string(0),
                trackName: row.string(1),
                releaseName: row.optionalString(2),
                artworkURL: row.optionalString(3),
                durationMs: row.optionalInt64(4),
                plays: row.int(5)
            )
        }
    }

    // MARK: - Drill-Down Reports (matching `src/actions/library.rs`)

    func artistReport(artist: String, year: Int? = nil) throws -> ArtistReport? {
        let years = try connection.query(
            """
            SELECT CAST(substr(played_at_iso, 1, 4) AS INTEGER) AS yr, COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE
            GROUP BY yr
            ORDER BY yr ASC
            """,
            bindings: [.text(artist)]
        ) { YearPlays(year: $0.int(0), plays: $0.int(1)) }

        guard !years.isEmpty else { return nil }

        let selectedYear = year.flatMap { y in years.contains(where: { $0.year == y }) ? y : nil }
        let utcYearBounds: (Int64, Int64)? = selectedYear.flatMap { y in
            guard let start = RewindDateParser.parse(String(format: "%04d-01-01T00:00:00Z", y)),
                  let end = RewindDateParser.parse(String(format: "%04d-01-01T00:00:00Z", y + 1))
            else { return nil }
            return (Int64(start.timeIntervalSince1970), Int64(end.timeIntervalSince1970))
        }

        let canonicalArtist = try connection.queryOne(
            """
            SELECT artist_name
            FROM listens INDEXED BY idx_listens_artist_played_at
            WHERE artist_name = ? COLLATE NOCASE
            GROUP BY artist_name
            ORDER BY COUNT(*) DESC, MAX(played_at) DESC
            LIMIT 1
            """,
            bindings: [.text(artist)]
        ) { $0.string(0) } ?? artist

        let yearClause = utcYearBounds == nil ? "" : "AND played_at >= ? AND played_at < ?"
        let baseBindings: [SQLiteValue] = utcYearBounds.map {
            [.text(artist), .int64($0.0), .int64($0.1)]
        } ?? [.text(artist)]

        let summaryResult: PlaySummary? = try connection.queryOne(
            """
            SELECT COUNT(*) AS plays,
                   COUNT(DISTINCT track_name COLLATE NOCASE) AS tracks,
                   COUNT(DISTINCT NULLIF(release_name, '') COLLATE NOCASE) AS albums,
                   COALESCE(SUM(duration_ms), 0) AS listening_ms,
                   MAX(artwork_url) AS artwork_url,
                   MIN(played_at) AS first_played_at,
                   MAX(played_at) AS last_played_at
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE \(yearClause)
            """,
            bindings: baseBindings
        ) { row -> PlaySummary? in
            let plays = row.int(0)
            guard plays > 0 else { return nil }
            return PlaySummary(
                plays: plays,
                tracks: row.int(1),
                albums: row.int(2),
                listeningMs: row.int64(3),
                durationMs: nil,
                artworkURL: row.optionalString(4),
                firstPlayedAt: row.optionalInt64(5).map { Date(timeIntervalSince1970: TimeInterval($0)) },
                lastPlayedAt: row.optionalInt64(6).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        } ?? nil
        guard let summary = summaryResult else { return nil }

        let tracks = try connection.query(
            """
            SELECT track_name, MAX(release_name), MAX(artwork_url), MAX(duration_ms), COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE \(yearClause)
            GROUP BY track_name COLLATE NOCASE
            ORDER BY plays DESC, track_name COLLATE NOCASE ASC
            LIMIT 100
            """,
            bindings: baseBindings
        ) { row in
            TrackPlays(
                trackName: row.string(0),
                releaseName: row.optionalString(1),
                artworkURL: row.optionalString(2),
                durationMs: row.optionalInt64(3),
                plays: row.int(4)
            )
        }

        let albums = try connection.query(
            """
            SELECT release_name, MAX(artwork_url), COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE \(yearClause)
              AND release_name IS NOT NULL AND release_name != ''
            GROUP BY release_name COLLATE NOCASE
            ORDER BY plays DESC, release_name COLLATE NOCASE ASC
            LIMIT 100
            """,
            bindings: baseBindings
        ) { row in
            RankedAlbum(
                artistName: canonicalArtist,
                releaseName: row.string(0),
                artworkURL: row.optionalString(1),
                plays: row.int(2)
            )
        }

        let recent = try connection.query(
            """
            SELECT local_id, remote_id, artist_name, track_name, release_name,
                   duration_ms, isrc, external_id, source, played_at, artwork_url
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE \(yearClause)
            ORDER BY played_at DESC, local_id DESC
            LIMIT 20
            """,
            bindings: baseBindings
        ) { Self.mapListen($0) }

        return ArtistReport(
            artistName: canonicalArtist,
            selectedYear: selectedYear,
            summary: summary,
            tracks: tracks,
            albums: albums,
            years: years,
            recent: recent
        )
    }

    func albumReport(artist: String, release: String) throws -> AlbumReport? {
        let bindings: [SQLiteValue] = [.text(artist), .text(release)]

        let summaryResult: PlaySummary? = try connection.queryOne(
            """
            SELECT COUNT(*) AS plays,
                   COUNT(DISTINCT track_name COLLATE NOCASE) AS tracks,
                   COALESCE(SUM(duration_ms), 0) AS listening_ms,
                   MAX(artwork_url) AS artwork_url,
                   MIN(played_at) AS first_played_at,
                   MAX(played_at) AS last_played_at
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            """,
            bindings: bindings
        ) { row -> PlaySummary? in
            let plays = row.int(0)
            guard plays > 0 else { return nil }
            return PlaySummary(
                plays: plays,
                tracks: row.int(1),
                albums: 1,
                listeningMs: row.int64(2),
                durationMs: nil,
                artworkURL: row.optionalString(3),
                firstPlayedAt: row.optionalInt64(4).map { Date(timeIntervalSince1970: TimeInterval($0)) },
                lastPlayedAt: row.optionalInt64(5).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        } ?? nil
        guard let summary = summaryResult else { return nil }

        let canonicalArtist = try connection.queryOne(
            """
            SELECT artist_name FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            GROUP BY artist_name ORDER BY COUNT(*) DESC, MAX(played_at) DESC LIMIT 1
            """,
            bindings: bindings
        ) { $0.string(0) } ?? artist

        let canonicalRelease = try connection.queryOne(
            """
            SELECT release_name FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            GROUP BY release_name ORDER BY COUNT(*) DESC, MAX(played_at) DESC LIMIT 1
            """,
            bindings: bindings
        ) { $0.string(0) } ?? release

        let tracks = try connection.query(
            """
            SELECT track_name, MAX(release_name), MAX(artwork_url), MAX(duration_ms), COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            GROUP BY track_name COLLATE NOCASE
            ORDER BY plays DESC, track_name COLLATE NOCASE ASC
            LIMIT 100
            """,
            bindings: bindings
        ) { row in
            TrackPlays(
                trackName: row.string(0),
                releaseName: row.optionalString(1),
                artworkURL: row.optionalString(2),
                durationMs: row.optionalInt64(3),
                plays: row.int(4)
            )
        }

        let years = try connection.query(
            """
            SELECT CAST(substr(played_at_iso, 1, 4) AS INTEGER) AS yr, COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            GROUP BY yr ORDER BY yr ASC
            """,
            bindings: bindings
        ) { YearPlays(year: $0.int(0), plays: $0.int(1)) }

        let recent = try connection.query(
            """
            SELECT local_id, remote_id, artist_name, track_name, release_name,
                   duration_ms, isrc, external_id, source, played_at, artwork_url
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND release_name = ? COLLATE NOCASE
            ORDER BY played_at DESC, local_id DESC
            LIMIT 20
            """,
            bindings: bindings
        ) { Self.mapListen($0) }

        return AlbumReport(
            artistName: canonicalArtist,
            releaseName: canonicalRelease,
            summary: summary,
            tracks: tracks,
            years: years,
            recent: recent
        )
    }

    func trackReport(artist: String, track: String) throws -> TrackReport? {
        let bindings: [SQLiteValue] = [.text(artist), .text(track)]

        let summaryResult: PlaySummary? = try connection.queryOne(
            """
            SELECT COUNT(*) AS plays,
                   COUNT(DISTINCT NULLIF(release_name, '') COLLATE NOCASE) AS albums,
                   COALESCE(SUM(duration_ms), 0) AS listening_ms,
                   MAX(duration_ms) AS duration_ms,
                   MAX(artwork_url) AS artwork_url,
                   MIN(played_at) AS first_played_at,
                   MAX(played_at) AS last_played_at
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
            """,
            bindings: bindings
        ) { row -> PlaySummary? in
            let plays = row.int(0)
            guard plays > 0 else { return nil }
            return PlaySummary(
                plays: plays,
                tracks: 1,
                albums: row.int(1),
                listeningMs: row.int64(2),
                durationMs: row.optionalInt64(3),
                artworkURL: row.optionalString(4),
                firstPlayedAt: row.optionalInt64(5).map { Date(timeIntervalSince1970: TimeInterval($0)) },
                lastPlayedAt: row.optionalInt64(6).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        } ?? nil
        guard let summary = summaryResult else { return nil }

        let canonicalArtist = try connection.queryOne(
            """
            SELECT artist_name FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
            GROUP BY artist_name ORDER BY COUNT(*) DESC, MAX(played_at) DESC LIMIT 1
            """,
            bindings: bindings
        ) { $0.string(0) } ?? artist

        let canonicalTrack = try connection.queryOne(
            """
            SELECT track_name FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
            GROUP BY track_name ORDER BY COUNT(*) DESC, MAX(played_at) DESC LIMIT 1
            """,
            bindings: bindings
        ) { $0.string(0) } ?? track

        let albums = try connection.query(
            """
            SELECT release_name, MAX(artwork_url), COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
              AND release_name IS NOT NULL AND release_name != ''
            GROUP BY release_name COLLATE NOCASE
            ORDER BY plays DESC, release_name COLLATE NOCASE ASC
            LIMIT 50
            """,
            bindings: bindings
        ) { row in
            RankedAlbum(
                artistName: canonicalArtist,
                releaseName: row.string(0),
                artworkURL: row.optionalString(1),
                plays: row.int(2)
            )
        }

        let years = try connection.query(
            """
            SELECT CAST(substr(played_at_iso, 1, 4) AS INTEGER) AS yr, COUNT(*) AS plays
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
            GROUP BY yr ORDER BY yr ASC
            """,
            bindings: bindings
        ) { YearPlays(year: $0.int(0), plays: $0.int(1)) }

        let recent = try connection.query(
            """
            SELECT local_id, remote_id, artist_name, track_name, release_name,
                   duration_ms, isrc, external_id, source, played_at, artwork_url
            FROM listens
            WHERE artist_name = ? COLLATE NOCASE AND track_name = ? COLLATE NOCASE
            ORDER BY played_at DESC, local_id DESC
            LIMIT 100
            """,
            bindings: bindings
        ) { Self.mapListen($0) }

        return TrackReport(
            artistName: canonicalArtist,
            trackName: canonicalTrack,
            summary: summary,
            albums: albums,
            years: years,
            recent: recent
        )
    }

    // MARK: - History Filtering & FTS5 Instant Search

    func historyPage(
        query: String = "",
        period: HistoryPeriod? = nil,
        limit: Int = 50,
        offset: Int = 0,
        before: (playedAt: Date, localID: Int64)? = nil,
        includeTotal: Bool = true,
        calendar: Calendar = .current
    ) throws -> (listens: [Listen], total: Int) {
        var clauses: [String] = []
        var bindings: [SQLiteValue] = []

        if let period, let bounds = period.bounds(calendar: calendar) {
            clauses.append("l.played_at >= ? AND l.played_at < ?")
            bindings.append(.int64(Int64(bounds.start.timeIntervalSince1970)))
            bindings.append(.int64(Int64(bounds.end.timeIntervalSince1970)))
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var joinFTS = ""
        if !trimmed.isEmpty {
            if let ftsQuery = Self.makeFTSQuery(trimmed) {
                joinFTS = "JOIN listens_fts ON listens_fts.rowid = l.local_id"
                clauses.append("listens_fts MATCH ?")
                bindings.append(.text(ftsQuery))
            } else {
                let like = "%\(trimmed)%"
                clauses.append("(l.artist_name LIKE ? OR l.track_name LIKE ? OR l.release_name LIKE ?)")
                bindings.append(.text(like))
                bindings.append(.text(like))
                bindings.append(.text(like))
            }
        }

        let baseWhereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")

        let total: Int
        if includeTotal {
            total = try connection.queryOne(
                "SELECT COUNT(*) FROM listens l \(joinFTS) \(baseWhereSQL)",
                bindings: bindings
            ) { $0.int(0) } ?? 0
        } else {
            total = -1
        }

        // Keyset pagination avoids O(N) OFFSET scans when scrolling deep into 100k+ archives.
        var pageClauses = clauses
        var pageBindings = bindings
        let useKeyset = before != nil
        if let before {
            let ts = Int64(before.playedAt.timeIntervalSince1970)
            pageClauses.append("(l.played_at < ? OR (l.played_at = ? AND l.local_id < ?))")
            pageBindings.append(.int64(ts))
            pageBindings.append(.int64(ts))
            pageBindings.append(.int64(before.localID))
        }
        let pageWhereSQL = pageClauses.isEmpty ? "" : "WHERE " + pageClauses.joined(separator: " AND ")
        let paginationSQL = useKeyset ? "LIMIT ?" : "LIMIT ? OFFSET ?"
        if useKeyset {
            pageBindings.append(.int64(Int64(limit)))
        } else {
            pageBindings.append(.int64(Int64(limit)))
            pageBindings.append(.int64(Int64(offset)))
        }

        let rows = try connection.query(
            """
            SELECT l.local_id, l.remote_id, l.artist_name, l.track_name, l.release_name,
                   l.duration_ms, l.isrc, l.external_id, l.source, l.played_at, l.artwork_url
            FROM listens l
            \(joinFTS)
            \(pageWhereSQL)
            ORDER BY l.played_at DESC, l.local_id DESC
            \(paginationSQL)
            """,
            bindings: pageBindings
        ) { Self.mapListen($0) }

        return (rows, total)
    }

    func searchLibrary(_ rawQuery: String) throws -> SearchResults {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        guard let ftsQuery = Self.makeFTSQuery(trimmed) else {
            return .empty
        }

        let artists = try connection.query(
            """
            SELECT l.artist_name, COUNT(*) AS plays, MAX(l.artwork_url) AS artwork_url
            FROM listens l
            JOIN listens_fts ON listens_fts.rowid = l.local_id
            WHERE listens_fts MATCH ?
            GROUP BY l.artist_name COLLATE NOCASE
            ORDER BY (lower(l.artist_name) LIKE ?) DESC, plays DESC
            LIMIT 24
            """,
            bindings: [.text(ftsQuery), .text("%\(trimmed.lowercased())%")]
        ) { RankedArtist(artistName: $0.string(0), plays: $0.int(1), artworkURL: $0.optionalString(2)) }

        let albums = try connection.query(
            """
            SELECT l.artist_name, l.release_name, MAX(l.artwork_url) AS artwork_url, COUNT(*) AS plays
            FROM listens l
            JOIN listens_fts ON listens_fts.rowid = l.local_id
            WHERE listens_fts MATCH ? AND l.release_name IS NOT NULL AND l.release_name != ''
            GROUP BY l.artist_name COLLATE NOCASE, l.release_name COLLATE NOCASE
            ORDER BY (lower(l.release_name) LIKE ?) DESC, plays DESC
            LIMIT 24
            """,
            bindings: [.text(ftsQuery), .text("%\(trimmed.lowercased())%")]
        ) { RankedAlbum(artistName: $0.string(0), releaseName: $0.string(1), artworkURL: $0.optionalString(2), plays: $0.int(3)) }

        let tracks = try connection.query(
            """
            SELECT l.artist_name, l.track_name, MAX(l.release_name), MAX(l.artwork_url), MAX(l.duration_ms), COUNT(*) AS plays
            FROM listens l
            JOIN listens_fts ON listens_fts.rowid = l.local_id
            WHERE listens_fts MATCH ?
            GROUP BY l.artist_name COLLATE NOCASE, l.track_name COLLATE NOCASE
            ORDER BY (lower(l.track_name) LIKE ?) DESC, plays DESC
            LIMIT 30
            """,
            bindings: [.text(ftsQuery), .text("%\(trimmed.lowercased())%")]
        ) { RankedTrack(artistName: $0.string(0), trackName: $0.string(1), releaseName: $0.optionalString(2), artworkURL: $0.optionalString(3), durationMs: $0.optionalInt64(4), plays: $0.int(5)) }

        let listens = try connection.query(
            """
            SELECT l.local_id, l.remote_id, l.artist_name, l.track_name, l.release_name,
                   l.duration_ms, l.isrc, l.external_id, l.source, l.played_at, l.artwork_url
            FROM listens l
            JOIN listens_fts ON listens_fts.rowid = l.local_id
            WHERE listens_fts MATCH ?
            ORDER BY l.played_at DESC, l.local_id DESC
            LIMIT 50
            """,
            bindings: [.text(ftsQuery)]
        ) { Self.mapListen($0) }

        return SearchResults(query: trimmed, artists: artists, albums: albums, tracks: tracks, listens: listens)
    }

    // MARK: - Pending Scrobble Queue (Offline-Safe Apple Music Ingestion)

    @discardableResult
    func enqueueScrobble(_ item: ListenInsert) throws -> Bool {
        let ts = Int64(item.playedAt.timeIntervalSince1970)
        let nowTs = Int64(Date().timeIntervalSince1970)
        let changes = try connection.run(
            """
            INSERT OR IGNORE INTO pending_scrobbles (
                artist_name, track_name, release_name, duration_ms,
                isrc, external_id, source, artwork_url, played_at, created_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            bindings: [
                .text(item.artistName),
                .text(item.trackName),
                item.releaseName.map(SQLiteValue.text) ?? .null,
                item.durationMs.map(SQLiteValue.int64) ?? .null,
                item.isrc.map(SQLiteValue.text) ?? .null,
                item.externalID.map(SQLiteValue.text) ?? .null,
                .text(item.source),
                item.artworkURL.map(SQLiteValue.text) ?? .null,
                .int64(ts),
                .int64(nowTs),
            ]
        )
        return changes > 0
    }

    func fetchPendingScrobbles(limit: Int = 200) throws -> [PendingScrobble] {
        try connection.query(
            """
            SELECT id, artist_name, track_name, release_name, duration_ms,
                   isrc, external_id, source, artwork_url, played_at, retry_count, last_error
            FROM pending_scrobbles
            ORDER BY played_at ASC
            LIMIT ?
            """,
            bindings: [.int64(Int64(limit))]
        ) { row in
            PendingScrobble(
                id: row.int64(0),
                artistName: row.string(1),
                trackName: row.string(2),
                releaseName: row.optionalString(3),
                durationMs: row.optionalInt64(4),
                isrc: row.optionalString(5),
                externalID: row.optionalString(6),
                source: row.string(7),
                artworkURL: row.optionalString(8),
                playedAt: Date(timeIntervalSince1970: TimeInterval(row.int64(9))),
                retryCount: row.int(10),
                lastError: row.optionalString(11)
            )
        }
    }

    func pendingScrobbleCount() throws -> Int {
        try connection.queryOne("SELECT COUNT(*) FROM pending_scrobbles") { $0.int(0) } ?? 0
    }

    func removePendingScrobbles(ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try connection.transaction {
            try connection.runBatch(
                "DELETE FROM pending_scrobbles WHERE id = ?",
                rows: ids.map { [.int64($0)] }
            )
        }
    }

    func markPendingScrobblesFailed(ids: [Int64], error: String) throws {
        guard !ids.isEmpty else { return }
        try connection.transaction {
            try connection.runBatch(
                "UPDATE pending_scrobbles SET retry_count = retry_count + 1, last_error = ? WHERE id = ?",
                rows: ids.map { [.text(error), .int64($0)] }
            )
        }
    }

    // MARK: - Apple Music Snapshots & Catalog Deduplication

    func loadAppleMusicSnapshots() throws -> [String: AppleMusicSnapshot] {
        let rows = try connection.query(
            "SELECT persistent_id, artist_name, track_name, release_name, play_count, last_played_at FROM apple_music_snapshots"
        ) { row in
            AppleMusicSnapshot(
                persistentID: row.string(0),
                artistName: row.string(1),
                trackName: row.string(2),
                releaseName: row.optionalString(3),
                playCount: row.int(4),
                lastPlayedAt: row.optionalInt64(5).map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.persistentID, $0) })
    }

    func saveAppleMusicSnapshots(_ snapshots: [AppleMusicSnapshot]) throws {
        guard !snapshots.isEmpty else { return }
        try connection.transaction {
            let sql = """
                INSERT INTO apple_music_snapshots (persistent_id, artist_name, track_name, release_name, play_count, last_played_at)
                VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(persistent_id) DO UPDATE SET
                    artist_name = excluded.artist_name,
                    track_name = excluded.track_name,
                    release_name = excluded.release_name,
                    play_count = excluded.play_count,
                    last_played_at = excluded.last_played_at
                """
            try connection.runBatch(sql, rows: snapshots.map { snap in
                [
                    .text(snap.persistentID),
                    .text(snap.artistName),
                    .text(snap.trackName),
                    snap.releaseName.map(SQLiteValue.text) ?? .null,
                    .int64(Int64(snap.playCount)),
                    snap.lastPlayedAt.map { .int64(Int64($0.timeIntervalSince1970)) } ?? .null,
                ]
            })
        }
    }

    func hasSeenCatalogFingerprint(_ fingerprint: String) throws -> Bool {
        let found = try connection.queryOne(
            "SELECT 1 FROM seen_catalog_plays WHERE fingerprint = ?",
            bindings: [.text(fingerprint)]
        ) { $0.int(0) }
        return found != nil
    }

    func markCatalogFingerprintSeen(_ fingerprint: String, at date: Date = .now) throws {
        try connection.run(
            "INSERT OR IGNORE INTO seen_catalog_plays (fingerprint, seen_at) VALUES (?, ?)",
            bindings: [.text(fingerprint), .int64(Int64(date.timeIntervalSince1970))]
        )
    }

    // MARK: - Demo Seed (for immediate exploration without a server)

    func seedDemoLibrary(now: Date = .now) throws {
        let catalog: [(artist: String, album: String, track: String, durationMs: Int64, plays: Int)] = [
            ("Radiohead", "In Rainbows", "Weird Fishes/Arpeggi", 318_000, 14),
            ("Radiohead", "In Rainbows", "Nude", 255_000, 9),
            ("Radiohead", "Kid A", "Everything In Its Right Place", 251_000, 8),
            ("Boards of Canada", "Music Has the Right to Children", "Roygbiv", 151_000, 12),
            ("Boards of Canada", "Geogaddi", "Music Is Math", 321_000, 7),
            ("Aphex Twin", "Selected Ambient Works 85-92", "Xtal", 294_000, 11),
            ("Aphex Twin", "Richard D. James Album", "Fingerbib", 228_000, 6),
            ("Daft Punk", "Discovery", "Digital Love", 301_000, 10),
            ("Daft Punk", "Discovery", "Something About Us", 232_000, 8),
            ("Four Tet", "There Is Love in You", "Love Cry", 553_000, 9),
            ("Four Tet", "Rounds", "She Moves She", 281_000, 6),
            ("LCD Soundsystem", "Sound of Silver", "All My Friends", 457_000, 10),
            ("Khruangbin", "Con Todo El Mundo", "Friday Morning", 410_000, 7),
            ("Floating Points", "Crush", "LesAlpx", 286_000, 6),
            ("Nujabes", "Modal Soul", "Feather", 175_000, 8),
            ("Frank Ocean", "Blonde", "Nights", 307_000, 9),
        ]

        var inserts: [ListenInsert] = []
        var remoteID: Int64 = 10_000
        var offsetHours: Double = 1.5

        for entry in catalog {
            for idx in 0..<entry.plays {
                remoteID += 1
                // Spread listens across recent days, months, and previous years so YearChart & ranges look rich.
                let daysBack: Double = switch idx {
                case 0...2: Double(idx) * 1.8 + (offsetHours / 24.0)
                case 3...5: Double(idx) * 8.0 + 10.0
                case 6...8: Double(idx) * 42.0
                default: Double(idx) * 115.0
                }
                let played = now.addingTimeInterval(-daysBack * 86_400)
                inserts.append(ListenInsert(
                    remoteID: remoteID,
                    artistName: entry.artist,
                    trackName: entry.track,
                    releaseName: entry.album,
                    durationMs: entry.durationMs,
                    isrc: nil,
                    externalID: nil,
                    source: idx % 3 == 0 ? "apple_music" : "spotify",
                    playedAt: played,
                    artworkURL: nil
                ))
                offsetHours += 3.2
            }
        }
        try upsertListens(inserts)
        try setSyncValue(String(remoteID), for: "last_remote_id")
        try setSyncValue(RewindDateParser.isoString(from: now), for: "last_sync_at")
    }

    // MARK: - Helpers

    private static func mapListen(_ row: SQLiteRow) -> Listen {
        Listen(
            localID: row.int64(0),
            remoteID: row.optionalInt64(1),
            artistName: row.string(2),
            trackName: row.string(3),
            releaseName: row.optionalString(4),
            durationMs: row.optionalInt64(5),
            isrc: row.optionalString(6),
            externalID: row.optionalString(7),
            source: row.string(8),
            playedAt: Date(timeIntervalSince1970: TimeInterval(row.int64(9))),
            artworkURL: row.optionalString(10)
        )
    }

    /// Converts user input into a safe FTS5 prefix query (`"foo"* "bar"*`).
    static func makeFTSQuery(_ raw: String) -> String? {
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " ")
    }
}
