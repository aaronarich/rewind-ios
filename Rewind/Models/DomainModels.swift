import Foundation

enum StatsRange: String, CaseIterable, Identifiable, Codable, Sendable {
    case days7 = "7d"
    case days30 = "30d"
    case days90 = "90d"
    case days365 = "365d"
    case all = "all"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .days7: "7D"
        case .days30: "30D"
        case .days90: "90D"
        case .days365: "365D"
        case .all: "ALL"
        }
    }

    /// Long form for menus and VoiceOver.
    var spokenLabel: String {
        switch self {
        case .days7: "Last 7 days"
        case .days30: "Last 30 days"
        case .days90: "Last 90 days"
        case .days365: "Last 365 days"
        case .all: "All time"
        }
    }

    func sinceTimestamp(now: Date = .now) -> Int64? {
        let days: Double? = switch self {
        case .days7: 7
        case .days30: 30
        case .days90: 90
        case .days365: 365
        case .all: nil
        }
        guard let days else { return nil }
        return Int64(now.timeIntervalSince1970 - days * 86_400)
    }
}

struct Listen: Identifiable, Hashable, Codable, Sendable {
    let localID: Int64
    let remoteID: Int64?
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let isrc: String?
    let externalID: String?
    let source: String
    let playedAt: Date
    let artworkURL: String?

    var id: Int64 { localID }
}

struct ListenInsert: Hashable, Sendable {
    let remoteID: Int64?
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let isrc: String?
    let externalID: String?
    let source: String
    let playedAt: Date
    let artworkURL: String?
}

enum NowPlayingOrigin: String, Sendable, Equatable {
    case spotifyAppRemote = "Spotify SDK"
    case spotifyWebAPI = "Spotify Live"
    case appleMusicLocal = "Apple Music"
    case rewindServer = "Rewind"

    var badgeLabel: String {
        switch self {
        case .spotifyAppRemote: "SPOTIFY SDK"
        case .spotifyWebAPI: "SPOTIFY LIVE"
        case .appleMusicLocal: "APPLE MUSIC"
        case .rewindServer: "REWIND"
        }
    }
}

struct NowPlayingTrack: Hashable, Sendable {
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let progressMs: Int64?
    let source: String
    let artworkURL: String?
    let startedAt: Date?
    let expiresAt: Date?
    let isPaused: Bool
    let origin: NowPlayingOrigin
}

struct RankedArtist: Identifiable, Hashable, Codable, Sendable {
    let artistName: String
    let plays: Int
    let artworkURL: String?

    var id: String { artistName.lowercased() }
}

struct RankedTrack: Identifiable, Hashable, Codable, Sendable {
    let artistName: String
    let trackName: String
    let releaseName: String?
    let artworkURL: String?
    let durationMs: Int64?
    let plays: Int

    var id: String { "\(artistName.lowercased())\u{0}\(trackName.lowercased())" }
}

struct RankedAlbum: Identifiable, Hashable, Codable, Sendable {
    let artistName: String
    let releaseName: String
    let artworkURL: String?
    let plays: Int

    var id: String { "\(artistName.lowercased())\u{0}\(releaseName.lowercased())" }
}

struct ListeningStats: Codable, Sendable, Equatable {
    let range: StatsRange
    let totalListens: Int
    let uniqueArtists: Int
    let uniqueTracks: Int
    let totalListeningMs: Int64
    let topArtists: [RankedArtist]
    let topTracks: [RankedTrack]
    let topAlbums: [RankedAlbum]

    static let empty = ListeningStats(
        range: .days30,
        totalListens: 0,
        uniqueArtists: 0,
        uniqueTracks: 0,
        totalListeningMs: 0,
        topArtists: [],
        topTracks: [],
        topAlbums: []
    )
}

struct PlaySummary: Codable, Sendable, Equatable {
    let plays: Int
    let tracks: Int
    let albums: Int
    let listeningMs: Int64
    let durationMs: Int64?
    let artworkURL: String?
    let firstPlayedAt: Date?
    let lastPlayedAt: Date?
}

struct TrackPlays: Identifiable, Hashable, Codable, Sendable {
    let trackName: String
    let releaseName: String?
    let artworkURL: String?
    let durationMs: Int64?
    let plays: Int

    var id: String { trackName.lowercased() }
}

struct YearPlays: Identifiable, Hashable, Codable, Sendable {
    let year: Int
    let plays: Int

    var id: Int { year }
}

struct ArtistReport: Codable, Sendable, Equatable {
    let artistName: String
    let selectedYear: Int?
    let summary: PlaySummary
    let tracks: [TrackPlays]
    let albums: [RankedAlbum]
    let years: [YearPlays]
    let recent: [Listen]
}

struct AlbumReport: Codable, Sendable, Equatable {
    let artistName: String
    let releaseName: String
    let summary: PlaySummary
    let tracks: [TrackPlays]
    let years: [YearPlays]
    let recent: [Listen]
}

struct TrackReport: Codable, Sendable, Equatable {
    let artistName: String
    let trackName: String
    let summary: PlaySummary
    let albums: [RankedAlbum]
    let years: [YearPlays]
    let recent: [Listen]
}

struct SearchResults: Sendable, Equatable {
    let query: String
    let artists: [RankedArtist]
    let albums: [RankedAlbum]
    let tracks: [RankedTrack]
    let listens: [Listen]

    var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && tracks.isEmpty && listens.isEmpty
    }

    static let empty = SearchResults(query: "", artists: [], albums: [], tracks: [], listens: [])
}

struct HistoryPeriod: Equatable, Hashable, Sendable {
    var year: Int
    var month: Int?
    var day: Int?

    static func daysIn(year: Int, month: Int, calendar: Calendar = .current) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date)
        else { return 31 }
        return range.count
    }

    func bounds(calendar: Calendar = .current) -> (start: Date, end: Date)? {
        var comps = DateComponents()
        comps.year = year
        comps.month = month ?? 1
        comps.day = day ?? 1
        guard let start = calendar.date(from: comps) else { return nil }

        let end: Date?
        if month == nil {
            end = calendar.date(byAdding: .year, value: 1, to: start)
        } else if day == nil {
            end = calendar.date(byAdding: .month, value: 1, to: start)
        } else {
            end = calendar.date(byAdding: .day, value: 1, to: start)
        }
        guard let end else { return nil }
        return (start, end)
    }

    func shifted(by step: Int, calendar: Calendar = .current) -> HistoryPeriod {
        if month == nil {
            return HistoryPeriod(year: year + step, month: nil, day: nil)
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day ?? 1
        guard let current = calendar.date(from: comps) else { return self }

        let shiftedDate: Date?
        if day == nil {
            shiftedDate = calendar.date(byAdding: .month, value: step, to: current)
        } else {
            shiftedDate = calendar.date(byAdding: .day, value: step, to: current)
        }
        guard let shiftedDate else { return self }
        let out = calendar.dateComponents([.year, .month, .day], from: shiftedDate)
        return HistoryPeriod(
            year: out.year ?? year,
            month: out.month,
            day: day == nil ? nil : out.day
        )
    }

    func description(calendar: Calendar = .current) -> String {
        guard let month else { return String(year) }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day ?? 1
        guard let date = calendar.date(from: comps) else { return String(year) }
        if day == nil {
            return date.formatted(.dateTime.month(.wide).year())
        }
        return date.formatted(.dateTime.day().month(.wide).year())
    }
}

struct PendingScrobble: Identifiable, Hashable, Sendable {
    let id: Int64
    let artistName: String
    let trackName: String
    let releaseName: String?
    let durationMs: Int64?
    let isrc: String?
    let externalID: String?
    let source: String
    let artworkURL: String?
    let playedAt: Date
    let retryCount: Int
    let lastError: String?
}

struct AppleMusicSnapshot: Hashable, Sendable {
    let persistentID: String
    let artistName: String
    let trackName: String
    let releaseName: String?
    let playCount: Int
    let lastPlayedAt: Date?
}

struct SyncStatus: Sendable, Equatable {
    var isSyncing: Bool = false
    var isBackfilling: Bool = false
    var syncedCount: Int = 0
    var totalRemoteCount: Int? = nil
    var lastSyncedAt: Date? = nil
    var usesSyncEndpoint: Bool = false
    var backfillComplete: Bool = false
    var backfillPausedUntil: Date? = nil
    var lastError: String? = nil

    var progress: Double? {
        guard let total = totalRemoteCount, total > 0 else { return nil }
        return min(1.0, max(0.0, Double(syncedCount) / Double(total)))
    }

    var isFullySynced: Bool {
        guard let total = totalRemoteCount, total > 0 else { return backfillComplete }
        return backfillComplete || syncedCount >= total
    }
}

/// Typed navigation destinations used across tabs for instant artist/album/track drill-downs.
enum LibraryRoute: Hashable, Sendable {
    case artist(name: String, year: Int? = nil)
    /// `zoomSource` is set only when pushed from an album tile, so the detail page can zoom
    /// out of that exact cover; every other entry point keeps the standard push.
    case album(artist: String, release: String, zoomSource: String? = nil)
    case track(artist: String, track: String)
}
