import SwiftUI

/// Track drill-down view mirroring `resources/js/pages/Track.tsx`.
struct TrackDetailView: View {
    let artistName: String
    let trackName: String

    @Environment(AppContainer.self) private var container
    @State private var report: TrackReport?
    @State private var isRefreshing = false
    @State private var lightboxItem: LightboxItem?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let report {
                    LazyVStack(spacing: 0) {
                        header(report)

                        YearBarChartView(years: report.years)

                        if !report.recent.isEmpty {
                            SectionBandHeader(
                                title: "Every play",
                                trailingLabel: "Latest \(report.recent.count) of \(report.summary.plays.formatted())"
                            )
                            .id("plays")
                            PagedSection(
                                items: report.recent,
                                itemNoun: "plays",
                                onPageChange: {
                                    withAnimation(.snappy(duration: 0.25)) {
                                        proxy.scrollTo("plays", anchor: .top)
                                    }
                                }
                            ) { listens, _ in
                                ListenListView(listens: listens, timestampStyle: .full, linksToTrack: false)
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
        .navigationTitle(report?.trackName ?? trackName)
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
            HStack(spacing: 14) {
                if let art = report.summary.artworkURL {
                    DitheredArtworkView(urlString: art, pixelGrid: 56)
                        .frame(width: 80, height: 80)
                        .onTapGesture {
                            lightboxItem = LightboxItem(
                                url: art,
                                title: report.trackName,
                                subtitle: report.artistName
                            )
                        }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("TRACK")
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(RewindColor.accent)
                    Text(report.trackName)
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                        .lineLimit(2)
                    NavigationLink(value: LibraryRoute.artist(name: report.artistName)) {
                        Text("by \(report.artistName) →")
                            .font(RewindFont.bodyMedium)
                            .foregroundStyle(RewindColor.accent)
                    }
                    if let firstAlbum = report.albums.first {
                        NavigationLink(value: LibraryRoute.album(artist: report.artistName, release: firstAlbum.releaseName)) {
                            Text("on \(firstAlbum.releaseName)")
                                .font(RewindFont.caption)
                                .foregroundStyle(RewindColor.inkMuted)
                                .lineLimit(1)
                        }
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
                .init(label: "Length", value: RewindFormat.durationMs(report.summary.durationMs)),
                .init(label: "Time", value: RewindFormat.hours(fromMs: report.summary.listeningMs), accent: true),
            ])
            EditorialRule()
        }
    }
}
