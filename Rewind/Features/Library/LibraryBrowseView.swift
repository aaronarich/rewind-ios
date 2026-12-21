import SwiftUI

/// Instant offline library browser across all cached Artists, Albums, and Tracks.
struct LibraryBrowseView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case artists = "Artists"
        case albums = "Albums"
        case tracks = "Tracks"

        var id: String { rawValue }
    }

    @Environment(AppContainer.self) private var container
    @State private var segment: Segment = .artists
    @State private var range: StatsRange = .all
    @State private var sort: RewindDatabase.LibrarySort = .plays
    @State private var artists: [RankedArtist] = []
    @State private var albums: [RankedAlbum] = []
    @State private var tracks: [RankedTrack] = []
    @State private var isRefreshing = false
    @Namespace private var glassNS

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // Liquid Glass segment switcher
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 6) {
                        ForEach(Segment.allCases) { item in
                            let selected = segment == item
                            Button {
                                withAnimation(.snappy(duration: 0.22)) {
                                    segment = item
                                }
                            } label: {
                                Text(item.rawValue.uppercased())
                                    .font(RewindFont.monoLabelBold)
                                    .foregroundStyle(selected ? Color.white : RewindColor.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .contentShape(.capsule)
                                    .glassEffect(
                                        selected ? .regular.tint(RewindColor.brand) : .regular,
                                        in: .capsule
                                    )
                                    .glassEffectID(item.rawValue, in: glassNS)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                EditorialRule()

                switch segment {
                case .artists:
                    artistsList
                case .albums:
                    albumsGrid
                case .tracks:
                    tracksList
                }
            }
            .padding(.bottom, 32)
        }
        .background(RewindColor.paper)
        .navigationTitle("Library")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Range", selection: $range) {
                        ForEach(StatsRange.allCases) { r in
                            Text(r.label).tag(r)
                        }
                    }
                } label: {
                    Text(range.label)
                        .font(RewindFont.monoLabelBold)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(RewindDatabase.LibrarySort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        Text(sort.label)
                            .font(RewindFont.monoSmall)
                    }
                }
            }
        }
        .refreshable {
            await reload(forceRemote: true)
        }
        .task(id: "\(segment.rawValue)-\(range.rawValue)-\(sort.rawValue)-\(container.syncEngine.libraryRevision)") {
            await reload(forceRemote: false)
        }
    }

    private var artistsList: some View {
        let maxPlays = max(artists.first?.plays ?? 1, 1)
        return LazyVStack(spacing: 0) {
            if artists.isEmpty {
                emptyState
            } else {
                ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                    NavigationLink(value: LibraryRoute.artist(name: artist.artistName)) {
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", index + 1))
                                .font(RewindFont.monoSmall)
                                .foregroundStyle(RewindColor.inkSubtle)
                                .frame(width: 26, alignment: .leading)

                            DitheredArtworkView(urlString: artist.artworkURL, pixelGrid: 32, allowPressReveal: false)
                                .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(artist.artistName)
                                        .font(RewindFont.bodyMedium)
                                        .foregroundStyle(RewindColor.ink)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(RewindFormat.plays(artist.plays))
                                        .font(RewindFont.monoSmall)
                                        .monospacedDigit()
                                        .foregroundStyle(RewindColor.inkMuted)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(RewindColor.brandSoft)
                                        Rectangle()
                                            .fill(RewindColor.brand)
                                            .frame(width: max(6, geo.size.width * (Double(artist.plays) / Double(maxPlays))))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    EditorialRule(subtle: true)
                }
            }
        }
    }

    private var albumsGrid: some View {
        Group {
            if albums.isEmpty {
                emptyState
            } else {
                AlbumGridView(albums: albums, ranked: sort == .plays)
            }
        }
    }

    private var tracksList: some View {
        LazyVStack(spacing: 0) {
            if tracks.isEmpty {
                emptyState
            } else {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    NavigationLink(value: LibraryRoute.track(artist: track.artistName, track: track.trackName)) {
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", index + 1))
                                .font(RewindFont.monoSmall)
                                .foregroundStyle(RewindColor.inkSubtle)
                                .frame(width: 26, alignment: .leading)

                            DitheredArtworkView(urlString: track.artworkURL, pixelGrid: 32, allowPressReveal: false)
                                .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.trackName)
                                    .font(RewindFont.bodyMedium)
                                    .foregroundStyle(RewindColor.ink)
                                    .lineLimit(1)
                                Text(track.artistName)
                                    .font(RewindFont.caption)
                                    .foregroundStyle(RewindColor.inkMuted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text("\(track.plays)")
                                .font(RewindFont.monoLabelBold)
                                .monospacedDigit()
                                .foregroundStyle(RewindColor.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RewindColor.brandSoft)
                                .overlay(Rectangle().strokeBorder(RewindColor.accent, lineWidth: 1))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    EditorialRule(subtle: true)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("No library items cached yet.")
                .font(RewindFont.bodyMedium)
                .foregroundStyle(RewindColor.ink)
            Text("Sync your Rewind server from Overview or Settings.")
                .font(RewindFont.caption)
                .foregroundStyle(RewindColor.inkMuted)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private func reload(forceRemote: Bool) async {
        if container.isDemoMode || sort == .recent {
            do {
                switch segment {
                case .artists:
                    artists = try await container.database.browseArtists(sort: sort, limit: 250)
                case .albums:
                    albums = try await container.database.browseAlbums(sort: sort, limit: 200)
                case .tracks:
                    tracks = try await container.database.browseTracks(sort: sort, limit: 250)
                }
            } catch {}
            return
        }

        // 1. Show cached unified top-50 server charts immediately.
        if let cached = await container.syncEngine.cachedStats(range: range, limit: 50) {
            applyStats(cached)
        } else {
            // Fallback to local SQLite until first remote response arrives.
            if let localArtists = try? await container.database.browseArtists(sort: sort, limit: 50), artists.isEmpty {
                artists = localArtists
            }
            if let localAlbums = try? await container.database.browseAlbums(sort: sort, limit: 50), albums.isEmpty {
                albums = localAlbums
            }
            if let localTracks = try? await container.database.browseTracks(sort: sort, limit: 50), tracks.isEmpty {
                tracks = localTracks
            }
        }

        // 2. Refresh unified server charts on demand and persist in SQLite.
        // Keep existing cached server charts intact if refresh fails or is cancelled.
        isRefreshing = true
        defer { isRefreshing = false }
        if let remote = await container.syncEngine.refreshStats(username: container.username, range: range, limit: 50, force: forceRemote) {
            applyStats(remote)
        }
    }

    private func applyStats(_ stats: ListeningStats) {
        switch sort {
        case .alphabetical:
            artists = stats.topArtists.sorted { $0.artistName.localizedCaseInsensitiveCompare($1.artistName) == .orderedAscending }
            albums = stats.topAlbums.sorted { $0.releaseName.localizedCaseInsensitiveCompare($1.releaseName) == .orderedAscending }
            tracks = stats.topTracks.sorted { $0.trackName.localizedCaseInsensitiveCompare($1.trackName) == .orderedAscending }
        case .plays, .recent:
            artists = stats.topArtists
            albums = stats.topAlbums
            tracks = stats.topTracks
        }
    }
}
