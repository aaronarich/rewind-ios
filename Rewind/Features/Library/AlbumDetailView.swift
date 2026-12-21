import SwiftUI

/// Album drill-down view mirroring `resources/js/pages/Album.tsx`.
struct AlbumDetailView: View {
    let artistName: String
    let releaseName: String

    @Environment(AppContainer.self) private var container
    @State private var report: AlbumReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let report {
                    LazyVStack(spacing: 0) {
                        header(report)

                        YearBarChartView(years: report.years)

                        if !report.tracks.isEmpty {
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
                            EditorialRule()
                        }

                        if !report.recent.isEmpty {
                            SectionBandHeader(title: "Recent plays", trailingLabel: "Latest \(report.recent.count)")
                                .id(Section.recent)
                            PagedSection(
                                items: report.recent,
                                itemNoun: "plays",
                                onPageChange: { scroll(proxy, to: .recent) }
                            ) { listens, _ in
                                ListenListView(listens: listens)
                            }
                            EditorialRule()
                        }
                    }
                    .padding(.bottom, 32)
                } else {
                    ProgressView()
                        .padding(48)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .background(RewindColor.paper)
        .navigationTitle(report?.releaseName ?? releaseName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .refreshable {
            await loadReport(forceRemote: true)
        }
        .task(id: "\(artistName)-\(releaseName)") {
            await loadReport(forceRemote: false)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private enum Section: Hashable {
        case tracks, recent
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.snappy(duration: 0.25)) {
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
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let art = report.summary.artworkURL {
                    DitheredArtworkView(urlString: art, pixelGrid: 56)
                        .frame(width: 84, height: 84)
                        .onTapGesture {
                            lightboxItem = LightboxItem(
                                url: art,
                                title: report.releaseName,
                                subtitle: "\(report.artistName) · \(RewindFormat.plays(report.summary.plays))"
                            )
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("ALBUM")
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(RewindColor.accent)
                    Text(report.releaseName)
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(2)
                    NavigationLink(value: LibraryRoute.artist(name: report.artistName)) {
                        Text("by \(report.artistName) →")
                            .font(RewindFont.bodyMedium)
                            .foregroundStyle(RewindColor.accent)
                    }
                    Text("First played \(RewindFormat.shortDate(report.summary.firstPlayedAt))")
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(RewindColor.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)

            EditorialRule()

            MetricStrip(items: [
                .init(label: "Plays", value: report.summary.plays.formatted()),
                .init(label: "Tracks", value: report.summary.tracks.formatted()),
                .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
            ])
            EditorialRule()
        }
    }
}
