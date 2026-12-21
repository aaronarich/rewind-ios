import SwiftUI

/// Library browser across the server's top Artists, Albums, and Tracks, ten per page.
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
    @State private var hasLoadedOnce = false

    private static let listAnchor = "library-list"

    /// Demo mode and "Recent" sort read the local mirror, which has no notion of a server range.
    private var usesLocalMirror: Bool {
        container.isDemoMode || sort == .recent
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    GlassSegmentedBar(
                        options: Segment.allCases,
                        selection: $segment,
                        title: { $0.rawValue.uppercased() },
                        accessibilityTitle: { $0.rawValue }
                    )
                    .padding(.top, 4)

                    filterStrip

                    EditorialRule()
                        .id(Self.listAnchor)

                    Group {
                        switch segment {
                        case .artists: artistsList(proxy).band(.red)
                        case .albums: albumsGrid(proxy).band(.last)
                        case .tracks: tracksList(proxy).band(.green)
                        }
                    }
                    .transition(.opacity)
                    .id(segment)
                }
                .padding(.bottom, 32)
                .animation(.easeOut(duration: 0.2), value: segment)
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Library")
        .refreshIndicator(isActive: isRefreshing && hasLoadedOnce)
        .refreshable {
            await reload(forceRemote: true)
        }
        .task(id: "\(segment.rawValue)-\(range.rawValue)-\(sort.rawValue)-\(container.syncEngine.libraryRevision)") {
            await reload(forceRemote: false)
        }
    }

    // MARK: - Filters

    /// Range and sort as full-size Liquid Glass menu pills, replacing the two small text-only
    /// toolbar items that were easy to miss and hard to hit.
    private var filterStrip: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Range", selection: $range) {
                        ForEach(StatsRange.allCases) { option in
                            Text(option.spokenLabel).tag(option)
                        }
                    }
                } label: {
                    GlassPillLabel(
                        title: usesLocalMirror ? "CACHED" : range.spokenLabel.uppercased(),
                        showsChevron: true
                    )
                }
                .disabled(usesLocalMirror)
                .opacity(usesLocalMirror ? 0.45 : 1)
                .accessibilityLabel("Time range")
                .accessibilityValue(usesLocalMirror ? "Cached scrobbles" : range.spokenLabel)

                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(RewindDatabase.LibrarySort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    GlassPillLabel(
                        title: sort.label.uppercased(),
                        systemImage: "arrow.up.arrow.down",
                        showsChevron: true
                    )
                }
                .accessibilityLabel("Sort order")
                .accessibilityValue(sort.label)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.bottom, 6)
        }
    }

    // MARK: - Lists

    private func pageKey(_ name: String) -> String {
        "\(name)-\(range.rawValue)-\(sort.rawValue)"
    }

    private func scrollToTop(_ proxy: ScrollViewProxy) {
        withAnimation(.snappy(duration: 0.3)) {
            proxy.scrollTo(Self.listAnchor, anchor: .top)
        }
    }

    @ViewBuilder
    private func artistsList(_ proxy: ScrollViewProxy) -> some View {
        if artists.isEmpty {
            emptyState
        } else {
            let peak = sort == .plays ? artists.first?.plays : artists.map(\.plays).max()
            PagedSection(items: artists, itemNoun: "artists", onPageChange: { scrollToTop(proxy) }) { page, offset in
                EditorialRows(items: page) { index, artist in
                    RankedArtistRow(
                        artist: artist,
                        rank: sort == .plays ? offset + index + 1 : nil,
                        peakPlays: peak
                    )
                }
            }
            .id(pageKey("artists"))
            EditorialRule()
        }
    }

    @ViewBuilder
    private func albumsGrid(_ proxy: ScrollViewProxy) -> some View {
        if albums.isEmpty {
            emptyState
        } else {
            PagedSection(items: albums, itemNoun: "albums", onPageChange: { scrollToTop(proxy) }) { page, offset in
                AlbumGridView(albums: page, ranked: sort == .plays, rankOffset: offset)
            }
            .id(pageKey("albums"))
            EditorialRule()
        }
    }

    @ViewBuilder
    private func tracksList(_ proxy: ScrollViewProxy) -> some View {
        if tracks.isEmpty {
            emptyState
        } else {
            PagedSection(items: tracks, itemNoun: "tracks", onPageChange: { scrollToTop(proxy) }) { page, offset in
                EditorialRows(items: page) { index, track in
                    RankedTrackRow(track: track, rank: sort == .plays ? offset + index + 1 : nil)
                }
            }
            .id(pageKey("tracks"))
            EditorialRule()
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if hasLoadedOnce {
            EmptyBand(
                title: "Nothing cached yet",
                message: "Sync your Rewind server from Overview or Settings.",
                systemImage: "square.grid.2x2"
            )
        } else {
            LoadingBand(label: "Loading library")
        }
    }

    // MARK: - Loading

    private func reload(forceRemote: Bool) async {
        defer { hasLoadedOnce = true }

        if usesLocalMirror {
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

        let depth = OverviewView.chartDepth
        // 1. Show cached unified top-50 server charts immediately.
        if let cached = await container.syncEngine.cachedStats(range: range, limit: depth) {
            applyStats(cached)
            hasLoadedOnce = true
        } else {
            // Fallback to local SQLite until first remote response arrives.
            if let localArtists = try? await container.database.browseArtists(sort: sort, limit: depth), artists.isEmpty {
                artists = localArtists
            }
            if let localAlbums = try? await container.database.browseAlbums(sort: sort, limit: depth), albums.isEmpty {
                albums = localAlbums
            }
            if let localTracks = try? await container.database.browseTracks(sort: sort, limit: depth), tracks.isEmpty {
                tracks = localTracks
            }
        }

        // 2. Refresh unified server charts on demand and persist in SQLite.
        // Keep existing cached server charts intact if refresh fails or is cancelled.
        isRefreshing = true
        defer { isRefreshing = false }
        if let remote = await container.syncEngine.refreshStats(
            username: container.username,
            range: range,
            limit: depth,
            force: forceRemote
        ) {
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
