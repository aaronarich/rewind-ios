import SwiftUI

/// Artist drill-down view mirroring `resources/js/pages/Artist.tsx`.
struct ArtistDetailView: View {
    let artistName: String
    @State var selectedYear: Int?

    @Environment(AppContainer.self) private var container
    @State private var report: ArtistReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let report {
                    let pageKey = report.selectedYear.map(String.init) ?? "all"
                    LazyVStack(spacing: 0) {
                        header(report)

                        YearBarChartView(
                            years: report.years,
                            selectedYear: report.selectedYear,
                            onSelectYear: { nextYear in
                                withAnimation(.snappy(duration: 0.2)) {
                                    selectedYear = nextYear
                                }
                            }
                        )

                        if !report.tracks.isEmpty {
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
                            EditorialRule()
                        }

                        if !report.albums.isEmpty {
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
                            EditorialRule()
                        }

                        if !report.recent.isEmpty {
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
        .navigationTitle(report?.artistName ?? artistName)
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
        .task(id: "\(artistName)-\(selectedYear.map(String.init) ?? "all")") {
            await loadReport(forceRemote: false)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private enum Section: Hashable {
        case tracks, albums, recent
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.snappy(duration: 0.25)) {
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

        // 1. Show cached server report immediately if previously opened (0ms offline!).
        if let cached = await container.syncEngine.cachedArtistReport(artist: artistName, year: selectedYear) {
            report = cached
        } else if report == nil {
            // Instant partial preview from local listens while full server report downloads.
            report = try? await container.database.artistReport(artist: artistName, year: selectedYear)
        }

        // 2. Pull full authoritative artist data from Rewind and cache it locally.
        // Never overwrite an already-loaded full server report with partial local listens if refresh fails.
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
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let heroArt {
                    DitheredArtworkView(urlString: heroArt, pixelGrid: 56)
                        .frame(width: 76, height: 76)
                        .onTapGesture {
                            lightboxItem = LightboxItem(url: heroArt, title: report.artistName, subtitle: nil)
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(report.selectedYear.map { "ARTIST · \($0)" } ?? "ARTIST")
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(RewindColor.accent)
                    Text(report.artistName)
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(2)
                    Text("First played \(RewindFormat.shortDate(report.summary.firstPlayedAt)) · last \(RewindFormat.shortDate(report.summary.lastPlayedAt))")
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
                .init(label: "Albums", value: report.summary.albums.formatted()),
                .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
            ])
            EditorialRule()
        }
    }
}
