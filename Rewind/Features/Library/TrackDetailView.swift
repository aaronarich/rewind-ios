import SwiftUI

/// Track drill-down view mirroring `resources/js/pages/Track.tsx`.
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
            ScrollView {
                if let report {
                    LazyVStack(spacing: 0) {
                        header(report)

                        YearBarChartView(years: report.years)
                            .band(.red)

                        if !report.recent.isEmpty {
                            Group {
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
                                        withAnimation(.snappy(duration: 0.3)) {
                                            proxy.scrollTo(Self.playsAnchor, anchor: .top)
                                        }
                                    }
                                ) { listens, _ in
                                    EditorialRows(items: listens) { _, listen in
                                        PlayRowView(listen: listen)
                                    }
                                }
                                EditorialRule()
                            }
                            .band(.green)
                        }
                    }
                    .padding(.bottom, 32)
                    .transition(.opacity)
                } else {
                    LoadingBand(label: "Loading track")
                        .transition(.opacity)
                }
            }
        }
        .detailScreen(title: report?.trackName ?? trackName, isRefreshing: isRefreshing, hasContent: report != nil)
        .refreshable {
            await loadReport(forceRemote: true)
        }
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
        VStack(spacing: 0) {
            DetailHeader(
                eyebrow: "Track",
                title: report.trackName,
                artworkURL: report.summary.artworkURL,
                onTapArtwork: report.summary.artworkURL.map { url in
                    { lightboxItem = LightboxItem(url: url, title: report.trackName, subtitle: report.artistName) }
                }
            ) {
                NavigationLink(value: LibraryRoute.artist(name: report.artistName)) {
                    InlineLinkLabel(text: "by \(report.artistName) →")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Artist, \(report.artistName)")
                .padding(.vertical, 2)

                if let firstAlbum = report.albums.first {
                    NavigationLink(
                        value: LibraryRoute.album(artist: report.artistName, release: firstAlbum.releaseName)
                    ) {
                        InlineLinkLabel(
                            text: "on \(firstAlbum.releaseName) →",
                            font: RewindFont.caption,
                            color: RewindColor.inkMuted
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Album, \(firstAlbum.releaseName)")
                    .padding(.vertical, 4)
                }

                DetailMetaText(
                    text: "First played \(RewindFormat.shortDate(report.summary.firstPlayedAt))"
                )
            }

            MetricStrip(items: [
                .init(label: "Plays", value: report.summary.plays.formatted()),
                .init(label: "Length", value: RewindFormat.durationMs(report.summary.durationMs)),
                .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
            ])
            EditorialRule()
        }
    }
}
