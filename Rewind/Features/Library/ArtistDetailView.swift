import SwiftUI

/// Artist drill-down view with Family.co cards, interactive year chart filtering,
/// and cassette pull-to-refresh.
struct ArtistDetailView: View {
    let artistName: String
    @State var selectedYear: Int?

    @Environment(AppContainer.self) private var container
    @State private var report: ArtistReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    private enum Section: Hashable {
        case tracks, albums, recent
    }

    var body: some View {
        ScrollViewReader { proxy in
            CassetteRefreshScrollView(
                onRefresh: { await loadReport(forceRemote: true) },
                accentColor: BandPaint.red.pop
            ) {
                if let report {
                    let pageKey = report.selectedYear.map(String.init) ?? "all"
                    let isSwitchingYear = report.selectedYear != selectedYear && isRefreshing
                    LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                        header(report)

                        YearBarChartView(
                            years: report.years,
                            selectedYear: selectedYear,
                            onSelectYear: { nextYear in
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                    selectedYear = nextYear
                                }
                            }
                        )
                        .band(.red)

                        Group {
                            if !report.tracks.isEmpty {
                                FamilyCard {
                                    VStack(spacing: 0) {
                                        SectionBandHeader(
                                            title: report.selectedYear.map { "Top tracks in \($0)" } ?? "Top tracks",
                                            trailingLabel: countLabel(report.tracks.count, "track")
                                        )
                                        .id(Section.tracks)
                                        PagedSection(
                                            items: report.tracks,
                                            itemNoun: "tracks",
                                            onPageChange: { scroll(proxy, to: .tracks) }
                                        ) { tracks, offset in
                                            TrackRankingListView(
                                                artist: report.artistName,
                                                tracks: tracks,
                                                showAlbum: true,
                                                rankOffset: offset,
                                                peakPlays: report.tracks.first?.plays
                                            )
                                        }
                                        .id("tracks-\(pageKey)")
                                    }
                                }
                                .band(.green)
                            }

                            if !report.albums.isEmpty {
                                FamilyCard {
                                    VStack(spacing: 0) {
                                        SectionBandHeader(
                                            title: report.selectedYear.map { "Top albums in \($0)" } ?? "Top albums",
                                            trailingLabel: countLabel(report.albums.count, "album")
                                        )
                                        .id(Section.albums)
                                        PagedSection(
                                            items: report.albums,
                                            itemNoun: "albums",
                                            onPageChange: { scroll(proxy, to: .albums) }
                                        ) { albums, offset in
                                            AlbumGridView(albums: albums, ranked: true, rankOffset: offset)
                                        }
                                        .id("albums-\(pageKey)")
                                    }
                                }
                                .band(.last)
                            }

                            if !report.recent.isEmpty {
                                FamilyCard {
                                    VStack(spacing: 0) {
                                        SectionBandHeader(
                                            title: report.selectedYear.map { "Recent plays in \($0)" } ?? "Recent plays",
                                            trailingLabel: "Latest \(report.recent.count)"
                                        )
                                        .id(Section.recent)
                                        PagedSection(
                                            items: report.recent,
                                            itemNoun: "plays",
                                            onPageChange: { scroll(proxy, to: .recent) }
                                        ) { listens, _ in
                                            ListenListView(listens: listens) { url, title, subtitle in
                                                lightboxItem = LightboxItem(url: url, title: title, subtitle: subtitle)
                                            }
                                        }
                                        .id("recent-\(pageKey)")
                                    }
                                }
                                .band(report.albums.isEmpty ? .last : .lead)
                            }
                        }
                        .opacity(isSwitchingYear ? 0.4 : 1)
                        .animation(.easeOut(duration: 0.2), value: isSwitchingYear)
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 36)
                    .transition(.opacity)
                } else {
                    FamilyCard {
                        LoadingBand(label: "Loading artist")
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .transition(.opacity)
                }
            }
        }
        .detailScreen(title: report?.artistName ?? artistName, isRefreshing: isRefreshing, hasContent: report != nil)
        .task(id: "\(artistName)-\(selectedYear.map(String.init) ?? "all")") {
            await loadReport(forceRemote: false)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    private func countLabel(_ count: Int, _ noun: String) -> String {
        "\(count.formatted()) \(count == 1 ? noun : noun + "s")"
    }

    private func loadReport(forceRemote: Bool) async {
        if container.isDemoMode {
            report = try? await container.database.artistReport(artist: artistName, year: selectedYear)
            return
        }

        if let cached = await container.syncEngine.cachedArtistReport(artist: artistName, year: selectedYear) {
            report = cached
        } else if report == nil {
            report = try? await container.database.artistReport(artist: artistName, year: selectedYear)
        }

        isRefreshing = true
        defer { isRefreshing = false }
        if let remote = await container.syncEngine.fetchAndCacheArtistReport(
            username: container.username,
            artist: artistName,
            year: selectedYear,
            force: forceRemote
        ) {
            report = remote
        } else if report == nil {
            report = try? await container.database.artistReport(artist: artistName, year: selectedYear)
        }
    }

    private func header(_ report: ArtistReport) -> some View {
        let heroArt = report.albums.first?.artworkURL ?? report.summary.artworkURL
        return FamilyCard {
            VStack(spacing: 0) {
                DetailHeader(
                    eyebrow: report.selectedYear.map { "Artist · \($0)" } ?? "Artist",
                    title: report.artistName,
                    artworkURL: heroArt,
                    onTapArtwork: heroArt.map { url in
                        { lightboxItem = LightboxItem(url: url, title: report.artistName, subtitle: nil) }
                    }
                ) {
                    DetailMetaText(text: "First played \(RewindFormat.shortDate(report.summary.firstPlayedAt))")
                    DetailMetaText(text: "Last played \(RewindFormat.shortDate(report.summary.lastPlayedAt))")
                }

                MetricStrip(items: [
                    .init(label: "Plays", value: report.summary.plays.formatted()),
                    .init(label: "Tracks", value: report.summary.tracks.formatted()),
                    .init(label: "Albums", value: report.summary.albums.formatted()),
                    .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
                ])
            }
        }
        .band(.red)
    }
}
