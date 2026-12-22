import SwiftUI

/// Library browser across Artists, Albums, and Tracks with sliding segmented control,
/// Family-style floating filter/sort trays, and cassette pull-to-refresh.
struct LibraryBrowseView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case artists = "Artists"
        case albums = "Albums"
        case tracks = "Tracks"

        var id: String { rawValue }

        var paint: BandPaint {
            switch self {
            case .artists: .red
            case .albums: .last
            case .tracks: .green
            }
        }
    }

    private enum ActiveTray: Identifiable {
        case range
        case sort

        var id: Self { self }
    }

    @Environment(AppContainer.self) private var container
    @SceneStorage("library_segment") private var segment: Segment = .artists
    @SceneStorage("library_range") private var range: StatsRange = .all
    @SceneStorage("library_sort") private var sort: RewindDatabase.LibrarySort = .plays
    @State private var artists: [RankedArtist] = []
    @State private var albums: [RankedAlbum] = []
    @State private var tracks: [RankedTrack] = []
    @State private var isRefreshing = false
    @State private var hasLoadedOnce = false
    @State private var activeTray: ActiveTray?

    private static let listAnchor = "library-list"

    /// Uses the local SQLite mirror directly when fully synced, in demo mode, or sorting by recency.
    private var usesLocalMirror: Bool {
        container.isDemoMode || container.syncEngine.status.isFullySynced || sort == .recent
    }

    var body: some View {
        ScrollViewReader { proxy in
            CassetteRefreshScrollView(
                onRefresh: {
                    await container.syncNow()
                    await reload(forceRemote: true)
                },
                accentColor: segment.paint.pop
            ) {
                LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                    VStack(spacing: 10) {
                        FamilySegmentedControl(
                            options: Segment.allCases,
                            selection: $segment,
                            title: { $0.rawValue },
                            activeFill: RewindColor.primaryAction,
                            activeInk: RewindColor.primaryActionInk
                        )

                        filterStrip
                    }
                    .id(Self.listAnchor)

                    Group {
                        switch segment {
                        case .artists: artistsCard(proxy).band(.red)
                        case .albums: albumsCard(proxy).band(.last)
                        case .tracks: tracksCard(proxy).band(.green)
                        }
                    }
                    .transition(.opacity)
                    .id(segment)
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .padding(.top, 8)
                .padding(.bottom, 36)
                .animation(.easeOut(duration: 0.2), value: segment)
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.inline)
        .refreshIndicator(isActive: isRefreshing && hasLoadedOnce)
        .task(id: "\(segment.rawValue)-\(range.rawValue)-\(sort.rawValue)-\(container.syncEngine.libraryRevision)-\(container.syncEngine.archiveRevision)") {
            await reload(forceRemote: false)
        }
        .sheet(item: $activeTray) { tray in
            switch tray {
            case .range:
                rangeTray.band(segment.paint)
            case .sort:
                sortTray.band(segment.paint)
            }
        }
    }

    // MARK: - Tactile Filter Bar & Trays

    private var filterStrip: some View {
        HStack(spacing: 8) {
            FilterPillButton(
                title: range.spokenLabel,
                systemImage: "calendar",
                showsChevron: true,
                isActive: range != .all
            ) {
                activeTray = .range
            }
            .accessibilityLabel("Time range")
            .accessibilityValue(range.spokenLabel)

            FilterPillButton(
                title: sort.label,
                systemImage: "arrow.up.arrow.down",
                showsChevron: true,
                isActive: sort != .plays
            ) {
                activeTray = .sort
            }
            .accessibilityLabel("Sort order")
            .accessibilityValue(sort.label)

            Spacer(minLength: 0)
        }
    }

    private var rangeTray: some View {
        FamilyTray(
            title: "Time range",
            subtitle: usesLocalMirror && !container.isDemoMode && !container.syncEngine.status.isFullySynced
                ? "Filtering \(container.syncEngine.status.syncedCount.formatted()) synced plays"
                : "Choose how far back to rank your \(segment.rawValue.lowercased())",
            systemImage: "calendar"
        ) {
            VStack(spacing: 8) {
                ForEach(StatsRange.allCases) { option in
                    TrayOptionRow(
                        title: option.spokenLabel,
                        systemImage: rangeIcon(for: option),
                        isSelected: range == option
                    ) {
                        range = option
                        activeTray = nil
                    }
                }
            }
        }
    }

    private var sortTray: some View {
        FamilyTray(
            title: "Sort \(segment.rawValue.lowercased())",
            subtitle: "Order your library the way you want to browse",
            systemImage: "arrow.up.arrow.down"
        ) {
            VStack(spacing: 8) {
                ForEach(RewindDatabase.LibrarySort.allCases) { option in
                    TrayOptionRow(
                        title: option.label,
                        subtitle: sortSubtitle(for: option),
                        systemImage: sortIcon(for: option),
                        isSelected: sort == option
                    ) {
                        sort = option
                        activeTray = nil
                    }
                }
            }
        }
    }

    private func rangeIcon(for option: StatsRange) -> String {
        switch option {
        case .days7: "7.circle"
        case .days30: "30.circle"
        case .days90: "calendar"
        case .days365: "calendar.circle"
        case .all: "infinity"
        }
    }

    private func sortIcon(for option: RewindDatabase.LibrarySort) -> String {
        switch option {
        case .plays: "flame.fill"
        case .recent: "clock.fill"
        case .alphabetical: "textformat.abc"
        }
    }

    private func sortSubtitle(for option: RewindDatabase.LibrarySort) -> String {
        switch option {
        case .plays: "Highest total play count first"
        case .recent: "Most recently listened first"
        case .alphabetical: "Sorted alphabetically from A to Z"
        }
    }

    // MARK: - Cards

    private func pageKey(_ name: String) -> String {
        "\(name)-\(range.rawValue)-\(sort.rawValue)"
    }

    private func scrollToTop(_ proxy: ScrollViewProxy) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            proxy.scrollTo(Self.listAnchor, anchor: .top)
        }
    }

    @ViewBuilder
    private func artistsCard(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            if artists.isEmpty {
                emptyState
            } else {
                let peak = sort == .plays ? artists.first?.plays : artists.map(\.plays).max()
                VStack(spacing: 0) {
                    SectionBandHeader(title: "Artists", trailingLabel: "\(artists.count.formatted())")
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
                }
            }
        }
    }

    @ViewBuilder
    private func albumsCard(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            if albums.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    SectionBandHeader(title: "Albums", trailingLabel: "\(albums.count.formatted())")
                    PagedSection(items: albums, itemNoun: "albums", onPageChange: { scrollToTop(proxy) }) { page, offset in
                        AlbumGridView(albums: page, ranked: sort == .plays, rankOffset: offset)
                    }
                    .id(pageKey("albums"))
                }
            }
        }
    }

    @ViewBuilder
    private func tracksCard(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            if tracks.isEmpty {
                emptyState
            } else {
                VStack(spacing: 0) {
                    SectionBandHeader(title: "Tracks", trailingLabel: "\(tracks.count.formatted())")
                    PagedSection(items: tracks, itemNoun: "tracks", onPageChange: { scrollToTop(proxy) }) { page, offset in
                        EditorialRows(items: page) { index, track in
                            RankedTrackRow(track: track, rank: sort == .plays ? offset + index + 1 : nil)
                        }
                    }
                    .id(pageKey("tracks"))
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if hasLoadedOnce {
            EmptyBand(
                title: "Nothing here yet",
                message: "Pull down to wind the cassette and sync your Rewind library.",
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
                    artists = try await container.database.browseArtists(sort: sort, range: range, limit: 250)
                case .albums:
                    albums = try await container.database.browseAlbums(sort: sort, range: range, limit: 200)
                case .tracks:
                    tracks = try await container.database.browseTracks(sort: sort, range: range, limit: 250)
                }
            } catch {}
            return
        }

        let depth = OverviewView.chartDepth
        if let cached = await container.syncEngine.cachedStats(range: range, limit: depth) {
            applyStats(cached)
            hasLoadedOnce = true
        } else {
            if let localArtists = try? await container.database.browseArtists(sort: sort, range: range, limit: depth), artists.isEmpty {
                artists = localArtists
            }
            if let localAlbums = try? await container.database.browseAlbums(sort: sort, range: range, limit: depth), albums.isEmpty {
                albums = localAlbums
            }
            if let localTracks = try? await container.database.browseTracks(sort: sort, range: range, limit: depth), tracks.isEmpty {
                tracks = localTracks
            }
        }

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
