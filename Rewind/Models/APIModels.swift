import Foundation

// MARK: - Public Rewind API DTOs (`/api/*`)

struct VersionResponse: Decodable, Sendable {
    let app: String
    let version: String
}

struct PublicNowPlayingResponse: Decodable, Sendable {
    let username: String
    let playing: Bool
    let track: PublicNowPlayingTrackDTO?
    let lastListen: PublicListenDTO?

    enum CodingKeys: String, CodingKey {
        case username, playing, track
        case lastListen = "last_listen"
    }
}

struct PublicNowPlayingTrackDTO: Decodable, Sendable {
    let artist: String
    let track: String
    let album: String?
    let durationMs: Int64?
    let source: String
    let artworkURL: String?
    let startedAt: String?
    let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case artist, track, album, source
        case durationMs = "duration_ms"
        case artworkURL = "artwork_url"
        case startedAt = "started_at"
        case expiresAt = "expires_at"
    }

    func toDomain() -> NowPlayingTrack {
        NowPlayingTrack(
            artistName: artist,
            trackName: track,
            releaseName: album,
            durationMs: durationMs,
            progressMs: nil,
            source: source,
            artworkURL: artworkURL,
            startedAt: RewindDateParser.parse(startedAt),
            expiresAt: RewindDateParser.parse(expiresAt),
            isPaused: false,
            origin: .rewindServer
        )
    }
}

struct PublicRecentResponse: Decodable, Sendable {
    let username: String
    let page: Int
    let limit: Int
    let total: Int
    let listens: [PublicListenDTO]
}

struct PublicListenDTO: Decodable, Sendable {
    let artist: String
    let track: String
    let album: String?
    let durationMs: Int64?
    let isrc: String?
    let source: String
    let artworkURL: String?
    let playedAt: String

    enum CodingKeys: String, CodingKey {
        case artist, track, album, isrc, source
        case durationMs = "duration_ms"
        case artworkURL = "artwork_url"
        case playedAt = "played_at"
    }

    func toInsert() -> ListenInsert? {
        guard let date = RewindDateParser.parse(playedAt) else { return nil }
        return ListenInsert(
            remoteID: nil,
            artistName: artist,
            trackName: track,
            releaseName: album,
            durationMs: durationMs,
            isrc: isrc,
            externalID: nil,
            source: source,
            playedAt: date,
            artworkURL: artworkURL
        )
    }
}

struct PublicStatsResponse: Decodable, Sendable {
    let username: String
    let stats: PublicStatsDTO
}

struct PublicStatsDTO: Decodable, Sendable {
    let range: String
    let totalListens: Int?
    let uniqueArtists: Int?
    let uniqueTracks: Int?
    let totalListeningMs: Int64?
    let topArtists: [PublicRankedArtistDTO]?
    let topTracks: [PublicRankedTrackDTO]?
    let topAlbums: [PublicRankedAlbumDTO]?

    enum CodingKeys: String, CodingKey {
        case range
        case totalListens = "total_listens"
        case uniqueArtists = "unique_artists"
        case uniqueTracks = "unique_tracks"
        case totalListeningMs = "total_listening_ms"
        case topArtists = "top_artists"
        case topTracks = "top_tracks"
        case topAlbums = "top_albums"
    }

    func toDomain(requestedRange: StatsRange) -> ListeningStats {
        let resolvedRange = StatsRange(rawValue: range) ?? requestedRange
        let albums = (topAlbums ?? []).map {
            RankedAlbum(artistName: $0.artist, releaseName: $0.album, artworkURL: $0.artworkURL, plays: $0.plays)
        }
        // Enrich top artists with matching album artwork when available.
        var artByArtist: [String: String] = [:]
        for album in albums {
            if let art = album.artworkURL, artByArtist[album.artistName.lowercased()] == nil {
                artByArtist[album.artistName.lowercased()] = art
            }
        }
        let tracks = (topTracks ?? []).map {
            RankedTrack(
                artistName: $0.artist,
                trackName: $0.track,
                releaseName: $0.album,
                artworkURL: $0.artworkURL,
                durationMs: nil,
                plays: $0.plays
            )
        }
        for track in tracks {
            if let art = track.artworkURL, artByArtist[track.artistName.lowercased()] == nil {
                artByArtist[track.artistName.lowercased()] = art
            }
        }
        let artists = (topArtists ?? []).map {
            RankedArtist(
                artistName: $0.artist,
                plays: $0.plays,
                artworkURL: artByArtist[$0.artist.lowercased()]
            )
        }

        return ListeningStats(
            range: resolvedRange,
            totalListens: totalListens ?? 0,
            uniqueArtists: uniqueArtists ?? 0,
            uniqueTracks: uniqueTracks ?? 0,
            totalListeningMs: totalListeningMs ?? 0,
            topArtists: artists,
            topTracks: tracks,
            topAlbums: albums
        )
    }
}

struct PublicRankedArtistDTO: Decodable, Sendable {
    let artist: String
    let plays: Int
}

struct PublicRankedTrackDTO: Decodable, Sendable {
    let artist: String
    let track: String
    let album: String?
    let artworkURL: String?
    let plays: Int

    enum CodingKeys: String, CodingKey {
        case artist, track, album, plays
        case artworkURL = "artwork_url"
    }
}

struct PublicRankedAlbumDTO: Decodable, Sendable {
    let artist: String
    let album: String
    let artworkURL: String?
    let plays: Int

    enum CodingKeys: String, CodingKey {
        case artist, album, plays
        case artworkURL = "artwork_url"
    }
}

// MARK: - Inertia Drill-Down Report DTOs (`/user/{username}/{artist|album|track}`)

struct InertiaEnvelope<Props: Decodable & Sendable>: Decodable, Sendable {
    let component: String
    let props: Props
}

struct ArtistPagePropsDTO: Decodable, Sendable {
    let artist: String
    let year: Int?
    let report: ArtistReportDTO

    func toDomain() -> ArtistReport {
        ArtistReport(
            artistName: artist,
            selectedYear: year,
            summary: report.summary.toDomain(),
            tracks: report.tracks.map { $0.toDomain() },
            albums: report.albums.map { $0.toDomain() },
            years: report.years.compactMap { $0.toDomain() },
            recent: report.recent.compactMap { $0.toDomain() }
        )
    }
}

struct AlbumPagePropsDTO: Decodable, Sendable {
    let artist: String
    let album: String
    let report: AlbumReportDTO

    func toDomain() -> AlbumReport {
        AlbumReport(
            artistName: artist,
            releaseName: album,
            summary: report.summary.toDomain(),
            tracks: report.tracks.map { $0.toDomain() },
            years: report.years.compactMap { $0.toDomain() },
            recent: report.recent.compactMap { $0.toDomain() }
        )
    }
}

struct TrackPagePropsDTO: Decodable, Sendable {
    let artist: String
    let track: String
    let report: TrackReportDTO

    func toDomain() -> TrackReport {
        TrackReport(
            artistName: artist,
            trackName: track,
            summary: report.summary.toDomain(),
            albums: report.albums.map { $0.toDomain() },
            years: report.years.compactMap { $0.toDomain() },
            recent: report.recent.compactMap { $0.toDomain() }
        )
    }
}

struct ArtistReportDTO: Decodable, Sendable {
    let summary: PlaySummaryDTO
    let tracks: [TrackPlaysDTO]
    let albums: [AlbumPlaysDTO]
    let years: [YearPlaysDTO]
    let recent: [PlayedListenDTO]
}

struct AlbumReportDTO: Decodable, Sendable {
    let summary: PlaySummaryDTO
    let tracks: [TrackPlaysDTO]
    let years: [YearPlaysDTO]
    let recent: [PlayedListenDTO]
}

struct TrackReportDTO: Decodable, Sendable {
    let summary: PlaySummaryDTO
    let albums: [AlbumPlaysDTO]
    let years: [YearPlaysDTO]
    let recent: [PlayedListenDTO]
}

struct PlaySummaryDTO: Decodable, Sendable {
    let plays: Int
    let tracks: Int
    let albums: Int
    let listeningMs: Int64
    let durationMs: Int64?
    let artworkURL: String?
    let firstPlayedAt: String?
    let lastPlayedAt: String?

    enum CodingKeys: String, CodingKey {
        case plays, tracks, albums
        case listeningMs = "listening_ms"
        case durationMs = "duration_ms"
        case artworkURL = "artwork_url"
        case firstPlayedAt = "first_played_at"
        case lastPlayedAt = "last_played_at"
    }

    func toDomain() -> PlaySummary {
        PlaySummary(
            plays: plays,
            tracks: tracks,
            albums: albums,
            listeningMs: listeningMs,
            durationMs: durationMs,
            artworkURL: artworkURL,
            firstPlayedAt: RewindDateParser.parse(firstPlayedAt),
            lastPlayedAt: RewindDateParser.parse(lastPlayedAt)
        )
    }
}

struct TrackPlaysDTO: Decodable, Sendable {
    let trackName: String
    let releaseName: String?
    let artworkURL: String?
    let durationMs: Int64?
    let plays: Int

    enum CodingKeys: String, CodingKey {
        case plays
        case trackName = "track_name"
        case releaseName = "release_name"
        case artworkURL = "artwork_url"
        case durationMs = "duration_ms"
    }

    func toDomain() -> TrackPlays {
        TrackPlays(
            trackName: trackName,
            releaseName: releaseName,
            artworkURL: artworkURL,
            durationMs: durationMs,
            plays: plays
        )
    }
}

struct AlbumPlaysDTO: Decodable, Sendable {
    let artistName: String
    let releaseName: String
    let artworkURL: String?
    let plays: Int

    enum CodingKeys: String, CodingKey {
        case plays
        case artistName = "artist_name"
        case releaseName = "release_name"
        case artworkURL = "artwork_url"
    }

    func toDomain() -> RankedAlbum {
        RankedAlbum(artistName: artistName, releaseName: releaseName, artworkURL: artworkURL, plays: plays)
    }
}

struct YearPlaysDTO: Decodable, Sendable {
    let year: String
    let plays: Int

    func toDomain() -> YearPlays? {
        guard let y = Int(year) else { return nil }
        return YearPlays(year: y, plays: plays)
    }
}

struct PlayedListenDTO: Decodable, Sendable {
    let id: Int64
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let source: String
    let artworkURL: String?
    let playedAt: String

    enum CodingKeys: String, CodingKey {
        case id, source
        case artistName = "artist_name"
        case trackName = "track_name"
        case releaseName = "release_name"
        case durationMs = "duration_ms"
        case artworkURL = "artwork_url"
        case playedAt = "played_at"
    }

    func toDomain() -> Listen? {
        guard let date = RewindDateParser.parse(playedAt) else { return nil }
        return Listen(
            localID: id,
            remoteID: id,
            artistName: artistName,
            trackName: trackName,
            releaseName: releaseName,
            durationMs: durationMs,
            isrc: nil,
            externalID: nil,
            source: source,
            playedAt: date,
            artworkURL: artworkURL
        )
    }

    func toInsert() -> ListenInsert? {
        guard let date = RewindDateParser.parse(playedAt) else { return nil }
        return ListenInsert(
            remoteID: id,
            artistName: artistName,
            trackName: trackName,
            releaseName: releaseName,
            durationMs: durationMs,
            isrc: nil,
            externalID: nil,
            source: source,
            playedAt: date,
            artworkURL: artworkURL
        )
    }
}

// MARK: - Incremental Sync API DTOs (`/api/sync/listens`)

struct SyncListensResponse: Decodable, Sendable {
    let username: String
    let total: Int
    let nextAfterID: Int64?
    let hasMore: Bool
    let serverTime: String?
    let listens: [SyncListenDTO]

    enum CodingKeys: String, CodingKey {
        case username, total, listens
        case nextAfterID = "next_after_id"
        case hasMore = "has_more"
        case serverTime = "server_time"
    }
}

struct SyncListenDTO: Decodable, Sendable {
    let id: Int64
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let isrc: String?
    let externalID: String?
    let source: String
    let artworkURL: String?
    let playedAt: String

    enum CodingKeys: String, CodingKey {
        case id, isrc, source
        case artistName = "artist_name"
        case trackName = "track_name"
        case releaseName = "release_name"
        case durationMs = "duration_ms"
        case externalID = "external_id"
        case artworkURL = "artwork_url"
        case playedAt = "played_at"
    }

    func toInsert() -> ListenInsert? {
        guard let date = RewindDateParser.parse(playedAt) else { return nil }
        return ListenInsert(
            remoteID: id,
            artistName: artistName,
            trackName: trackName,
            releaseName: releaseName,
            durationMs: durationMs,
            isrc: isrc,
            externalID: externalID,
            source: source,
            playedAt: date,
            artworkURL: artworkURL
        )
    }
}

// MARK: - ListenBrainz Ingestion API DTOs (`/1/*`)

struct ValidateTokenResponse: Decodable, Sendable {
    let code: Int
    let message: String
    let valid: Bool
    let userName: String?

    enum CodingKeys: String, CodingKey {
        case code, message, valid
        case userName = "user_name"
    }
}

struct SubmitListensRequest: Encodable, Sendable {
    let listenType: String
    let payload: [SubmitListenItem]

    enum CodingKeys: String, CodingKey {
        case listenType = "listen_type"
        case payload
    }
}

struct SubmitListenItem: Encodable, Sendable {
    let listenedAt: Int64?
    let trackMetadata: SubmitTrackMetadata

    enum CodingKeys: String, CodingKey {
        case listenedAt = "listened_at"
        case trackMetadata = "track_metadata"
    }
}

struct SubmitTrackMetadata: Encodable, Sendable {
    let artistName: String
    let trackName: String
    let releaseName: String?
    let additionalInfo: SubmitAdditionalInfo?

    enum CodingKeys: String, CodingKey {
        case artistName = "artist_name"
        case trackName = "track_name"
        case releaseName = "release_name"
        case additionalInfo = "additional_info"
    }
}

struct SubmitAdditionalInfo: Encodable, Sendable {
    let durationMs: Int64?
    let isrc: String?
    let musicServiceName: String?
    let submissionClient: String?
    let submissionClientVersion: String?
    let artworkURL: String?

    enum CodingKeys: String, CodingKey {
        case isrc
        case durationMs = "duration_ms"
        case musicServiceName = "music_service_name"
        case submissionClient = "submission_client"
        case submissionClientVersion = "submission_client_version"
        case artworkURL = "artwork_url"
    }
}

// MARK: - Fast Zero-Allocation ISO-8601 / RFC 3339 Date Parser & Formatter

enum RewindDateParser {
    /// Parses RFC 3339 / ISO-8601 (`2026-12-21T14:00:00Z`, fractional seconds, `±HH:MM` offsets)
    /// and SQLite timestamps (`2026-12-21 14:00:00`) directly from UTF-8 bytes without allocating
    /// `ISO8601DateFormatter` instances. Falls back to `Date.ISO8601FormatStyle` for exotic inputs.
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        if let fast = parseFastUTCOrOffset(raw) {
            return fast
        }
        if let styled = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw) {
            return styled
        }
        if let styled = try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(raw) {
            return styled
        }
        return nil
    }

    /// Formats a `Date` as UTC `YYYY-MM-DDTHH:MM:SSZ` using integer calendar math (zero formatter allocation).
    static func isoString(from date: Date) -> String {
        let totalSeconds = Int64(floor(date.timeIntervalSince1970))
        let days = floorDiv(totalSeconds, 86_400)
        var rem = Int(totalSeconds - days * 86_400)
        let hour = rem / 3_600
        rem -= hour * 3_600
        let minute = rem / 60
        let second = rem - minute * 60
        let (year, month, day) = civilFromDays(days)

        var bytes = [UInt8](repeating: 0, count: 20)
        writeDigits(year, width: 4, into: &bytes, at: 0)
        bytes[4] = 0x2D // '-'
        writeDigits(month, width: 2, into: &bytes, at: 5)
        bytes[7] = 0x2D // '-'
        writeDigits(day, width: 2, into: &bytes, at: 8)
        bytes[10] = 0x54 // 'T'
        writeDigits(hour, width: 2, into: &bytes, at: 11)
        bytes[13] = 0x3A // ':'
        writeDigits(minute, width: 2, into: &bytes, at: 14)
        bytes[16] = 0x3A // ':'
        writeDigits(second, width: 2, into: &bytes, at: 17)
        bytes[19] = 0x5A // 'Z'
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func parseFastUTCOrOffset(_ raw: String) -> Date? {
        raw.utf8.withContiguousStorageIfAvailable { buf -> Date? in
            parseBytes(buf)
        } ?? {
            let arr = Array(raw.utf8)
            return arr.withUnsafeBufferPointer { parseBytes($0) }
        }()
    }

    private static func parseBytes(_ buf: UnsafeBufferPointer<UInt8>) -> Date? {
        let count = buf.count
        guard count >= 19 else { return nil }
        guard buf[4] == 0x2D, buf[7] == 0x2D,
              (buf[10] == 0x54 || buf[10] == 0x74 || buf[10] == 0x20),
              buf[13] == 0x3A, buf[16] == 0x3A
        else { return nil }

        guard let year = readDigits(buf, at: 0, length: 4),
              let month = readDigits(buf, at: 5, length: 2),
              let day = readDigits(buf, at: 8, length: 2),
              let hour = readDigits(buf, at: 11, length: 2),
              let minute = readDigits(buf, at: 14, length: 2),
              let second = readDigits(buf, at: 17, length: 2)
        else { return nil }

        guard (1...12).contains(month),
              (1...daysInMonth(year: year, month: month)).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second)
        else { return nil }

        var idx = 19
        var fraction: Double = 0
        if idx < count, buf[idx] == 0x2E { // '.'
            idx += 1
            var scale = 0.1
            var digitsSeen = 0
            while idx < count {
                let c = buf[idx]
                if c >= 0x30 && c <= 0x39 {
                    if digitsSeen < 9 {
                        fraction += Double(c - 0x30) * scale
                        scale *= 0.1
                    }
                    digitsSeen += 1
                    idx += 1
                } else {
                    break
                }
            }
            guard digitsSeen > 0 else { return nil }
        }

        var tzOffsetSeconds: Int64 = 0
        if idx < count {
            let tz = buf[idx]
            if tz == 0x5A || tz == 0x7A { // 'Z' or 'z'
                idx += 1
            } else if tz == 0x2B || tz == 0x2D { // '+' or '-'
                let sign: Int64 = tz == 0x2B ? 1 : -1
                idx += 1
                guard idx + 2 <= count, let tzHour = readDigits(buf, at: idx, length: 2), tzHour <= 23 else {
                    return nil
                }
                idx += 2
                var tzMin = 0
                if idx < count {
                    if buf[idx] == 0x3A { idx += 1 }
                    guard idx + 2 <= count, let m = readDigits(buf, at: idx, length: 2), m <= 59 else {
                        return nil
                    }
                    tzMin = m
                    idx += 2
                }
                tzOffsetSeconds = sign * Int64(tzHour * 3_600 + tzMin * 60)
            } else {
                return nil
            }
        }
        guard idx == count else { return nil }

        let days = daysFromCivil(year: year, month: month, day: day)
        let wholeSeconds = days * 86_400 + Int64(hour * 3_600 + minute * 60 + second) - tzOffsetSeconds
        return Date(timeIntervalSince1970: Double(wholeSeconds) + fraction)
    }

    private static func readDigits(_ buf: UnsafeBufferPointer<UInt8>, at offset: Int, length: Int) -> Int? {
        var value = 0
        for i in 0..<length {
            let b = buf[offset + i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            value = value * 10 + Int(b - 0x30)
        }
        return value
    }

    private static func writeDigits(_ value: Int, width: Int, into bytes: inout [UInt8], at offset: Int) {
        var v = max(0, value)
        for i in stride(from: width - 1, through: 0, by: -1) {
            bytes[offset + i] = UInt8(0x30 + (v % 10))
            v /= 10
        }
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: 31
        case 4, 6, 9, 11: 30
        case 2: (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ? 29 : 28
        default: 0
        }
    }

    /// Howard Hinnant's civil-to-days algorithm (days since 1970-01-01).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int64 {
        let y = Int64(month <= 2 ? year - 1 : year)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// Howard Hinnant's days-to-civil algorithm (days since 1970-01-01).
    private static func civilFromDays(_ z: Int64) -> (year: Int, month: Int, day: Int) {
        let shifted = z + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let doe = shifted - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        var y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        if m <= 2 { y += 1 }
        return (Int(y), Int(m), Int(d))
    }

    private static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        let r = a % b
        return (r != 0 && (r < 0) != (b < 0)) ? q - 1 : q
    }
}
