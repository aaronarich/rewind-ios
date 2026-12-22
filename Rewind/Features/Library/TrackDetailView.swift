import SwiftUI

/// Track drill-down view with Family.co cards and cassette pull-to-refresh.
struct TrackDetailView: View {
    let artistName: String
    let trackName: String

    @Environment(AppContainer.self) private var container
    @State private var report: TrackReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    private static let playsAnchor = "plays"

    var body: some View {
        ScrollViewReader { proxy in
            CassetteRefreshScrollView(
                onRefresh: { await loadReport(forceRemote: true) },
                accentColor: BandPaint.green.pop
            ) {
                if let report {
                    LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                        header(report)

                        YearBarChartView(years: report.years)
                            .band(.red)

                        if !report.recent.isEmpty {
                            FamilyCard {
                                VStack(spacing: 0) {
                                    SectionBandHeader(
                                        title: "Every play",
                                        trailingLabel: report.recent.count < report.summary.plays
                                            ? "Latest \(report.recent.count) of \(report.summary.plays.formatted())"
                                            : RewindFormat.plays(report.summary.plays)
                                    )
                                    .id(Self.playsAnchor)
                                    PagedSection(
                                        items: report.recent,
                                        itemNoun: "plays",
                                        onPageChange: {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                                proxy.scrollTo(Self.playsAnchor, anchor: .top)
                                            }
                                        }
                                    ) { listens, _ in
                                        EditorialRows(items: listens) { _, listen in
                                            PlayRowView(listen: listen)
                                        }
                                    }
                                }
                            }
                            .band(.green)
                        }
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .transition(.opacity)
                } else {
                    FamilyCard {
                        LoadingBand(label: "Loading track")
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.top, 8)
                    .transition(.opacity)
                }
            }
        }
        .detailScreen(title: report?.trackName ?? trackName, isRefreshing: isRefreshing, hasContent: report != nil)
        .task(id: "\(artistName)-\(trackName)") {
            await loadReport(forceRemote: false)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private func loadReport(forceRemote: Bool) async {
        if container.isDemoMode {
            report = try? await container.database.trackReport(artist: artistName, track: trackName)
            return
        }

        if let cached = await container.syncEngine.cachedTrackReport(artist: artistName, track: trackName) {
            report = cached
        } else if report == nil {
            report = try? await container.database.trackReport(artist: artistName, track: trackName)
        }

        isRefreshing = true
        defer { isRefreshing = false }
        if let remote = await container.syncEngine.fetchAndCacheTrackReport(
            username: container.username,
            artist: artistName,
            track: trackName,
            force: forceRemote
        ) {
            report = remote
        } else if report == nil {
            report = try? await container.database.trackReport(artist: artistName, track: trackName)
        }
    }

    private func header(_ report: TrackReport) -> some View {
        FamilyCard {
            VStack(spacing: 0) {
                DetailHeader(
                    eyebrow: "Track",
                    title: report.trackName,
                    artworkURL: report.summary.artworkURL,
                    onTapArtwork: report.summary.artworkURL.map { url in
                        { lightboxItem = LightboxItem(url: url, title: report.trackName, subtitle: report.artistName) }
                    }
                ) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            artistLink(report)
                            if let firstAlbum = report.albums.first {
                                albumLink(report, album: firstAlbum)
                            }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            artistLink(report)
                            if let firstAlbum = report.albums.first {
                                albumLink(report, album: firstAlbum)
                            }
                        }
                    }

                    DetailMetaText(text: "First played \(RewindFormat.shortDate(report.summary.firstPlayedAt))")
                }

                MetricStrip(items: [
                    .init(label: "Plays", value: report.summary.plays.formatted()),
                    .init(label: "Length", value: RewindFormat.durationMs(report.summary.durationMs)),
                    .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
                ])
            }
        }
        .band(.green)
    }

    private func artistLink(_ report: TrackReport) -> some View {
        NavigationLink(value: LibraryRoute.artist(name: report.artistName)) {
            InlineLinkLabel(text: "by \(report.artistName) →")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Artist, \(report.artistName)")
    }

    private func albumLink(_ report: TrackReport, album: RankedAlbum) -> some View {
        NavigationLink(value: LibraryRoute.album(artist: report.artistName, release: album.releaseName)) {
            InlineLinkLabel(
                text: "on \(album.releaseName) →",
                font: RewindFont.captionMedium,
                color: RewindColor.inkMuted
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Album, \(album.releaseName)")
    }
}
