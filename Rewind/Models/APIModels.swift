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

// MARK: - ISO-8601 Date Parsing Helpers

enum RewindDateParser {
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let date = standard.date(from: raw) {
            return date
        }
        // Fallback for SQLite space-separated timestamps (`YYYY-MM-DD HH:MM:SS`)
        let normalized = raw.replacingOccurrences(of: " ", with: "T") + (raw.hasSuffix("Z") ? "" : "Z")
        return standard.date(from: normalized)
    }

    static func isoString(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }
}
