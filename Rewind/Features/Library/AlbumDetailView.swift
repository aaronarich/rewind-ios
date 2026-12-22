import SwiftUI

/// Album drill-down view with Family.co cards and cassette pull-to-refresh.
struct AlbumDetailView: View {
    let artistName: String
    let releaseName: String

    @Environment(AppContainer.self) private var container
    @State private var report: AlbumReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    private enum Section: Hashable {
        case tracks, recent
    }

    var body: some View {
        ScrollViewReader { proxy in
            CassetteRefreshScrollView(
                onRefresh: { await loadReport(forceRemote: true) },
                accentColor: BandPaint.last.pop
            ) {
                if let report {
                    LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                        header(report)

                        YearBarChartView(years: report.years)
                            .band(.red)

                        if !report.tracks.isEmpty {
                            FamilyCard {
                                VStack(spacing: 0) {
                                    SectionBandHeader(
                                        title: "Top tracks",
                                        trailingLabel: "\(report.tracks.count) \(report.tracks.count == 1 ? "track" : "tracks")"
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
                                            showAlbum: false,
                                            rankOffset: offset,
                                            peakPlays: report.tracks.first?.plays
                                        )
                                    }
                                }
                            }
                            .band(.green)
                        }

                        if !report.recent.isEmpty {
                            FamilyCard {
                                VStack(spacing: 0) {
                                    SectionBandHeader(title: "Recent plays", trailingLabel: "Latest \(report.recent.count)")
                                        .id(Section.recent)
                                    PagedSection(
                                        items: report.recent,
                                        itemNoun: "plays",
                                        onPageChange: { scroll(proxy, to: .recent) }
                                    ) { listens, _ in
                                        ListenListView(listens: listens)
                                    }
                                }
                            }
                            .band(.last)
                        }
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .transition(.opacity)
                } else {
                    FamilyCard {
                        LoadingBand(label: "Loading album")
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .transition(.opacity)
                }
            }
        }
        .detailScreen(title: report?.releaseName ?? releaseName, isRefreshing: isRefreshing, hasContent: report != nil)
        .task(id: "\(artistName)-\(releaseName)") {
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

    private func loadReport(forceRemote: Bool) async {
        if container.isDemoMode {
            report = try? await container.database.albumReport(artist: artistName, release: releaseName)
            return
        }

        if let cached = await container.syncEngine.cachedAlbumReport(artist: artistName, release: releaseName) {
            report = cached
        } else if report == nil {
            report = try? await container.database.albumReport(artist: artistName, release: releaseName)
        }

        isRefreshing = true
        defer { isRefreshing = false }
        if let remote = await container.syncEngine.fetchAndCacheAlbumReport(
            username: container.username,
            artist: artistName,
            release: releaseName,
            force: forceRemote
        ) {
            report = remote
        } else if report == nil {
            report = try? await container.database.albumReport(artist: artistName, release: releaseName)
        }
    }

    private func header(_ report: AlbumReport) -> some View {
        FamilyCard {
            VStack(spacing: 0) {
                DetailHeader(
                    eyebrow: "Album",
                    title: report.releaseName,
                    artworkURL: report.summary.artworkURL,
                    onTapArtwork: report.summary.artworkURL.map { url in
                        {
                            lightboxItem = LightboxItem(
                                url: url,
                                title: report.releaseName,
                                subtitle: "\(report.artistName) · \(RewindFormat.plays(report.summary.plays))"
                            )
                        }
                    }
                ) {
                    NavigationLink(value: LibraryRoute.artist(name: report.artistName)) {
                        InlineLinkLabel(text: "by \(report.artistName) →")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Artist, \(report.artistName)")

                    DetailMetaText(text: "First played \(RewindFormat.shortDate(report.summary.firstPlayedAt))")
                }

                MetricStrip(items: [
                    .init(label: "Plays", value: report.summary.plays.formatted()),
                    .init(label: "Tracks", value: report.summary.tracks.formatted()),
                    .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
                ])
            }
        }
        .band(.last)
    }
}
