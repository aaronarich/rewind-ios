import SwiftUI

struct LightboxItem: Identifiable {
    let id = UUID()
    let url: String
    let title: String
    let subtitle: String?
}

/// Rewind Overview screen matching `ListeningReport.tsx` with Liquid Glass range switcher.
///
/// Every ranking is paged ten at a time over the server's top-50 response, which is the same
/// cached report the Library tab reads — so the two tabs share one request and one SQLite row.
struct OverviewView: View {
    @Environment(AppContainer.self) private var container
    @State private var selectedRange: StatsRange = .days30
    @State private var stats: ListeningStats = .empty
    @State private var recent: [Listen] = []
    @State private var isRefreshingStats = false
    @State private var hasLoadedOnce = false
    @State private var lightboxItem: LightboxItem?
    @State private var landings = Landings()

    let openNowPlaying: () -> Void

    /// Rows fetched per ranking; shared with `LibraryBrowseView` so both hit the same cache key.
    static let chartDepth = 50

    private enum Section: Hashable {
        case artists, tracks, albums, recent
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    GlassRangeBar(selection: $selectedRange)
                        .padding(.top, 4)

                    EditorialRule()

                    metricsGrid

                    if let active = container.nowPlaying.activeTrack {
                        nowPlayingFrame(active)
                    }

                    if !hasLoadedOnce && stats.totalListens == 0 {
                        LoadingBand(label: "Loading your listening")
                    } else {
                        topArtistsBand(proxy).band(.red)
                        topTracksBand(proxy).band(.green)
                        topAlbumsBand(proxy).band(.last)
                        recentBand(proxy).band(.lead)
                    }
                }
                .padding(.bottom, 32)
            }
            .rewindsToTop(while: container.whimsy.isRewinding)
        }
        .background(RewindColor.paper)
        .navigationTitle("Rewind")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    BrandMark(size: .sm)
                    Text("REWIND")
                        .font(RewindFont.monoMetricBold)
                        .tracking(1.2)
                        .foregroundStyle(RewindColor.ink)
                    if !container.username.isEmpty {
                        Text("@\(container.username)")
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.accent)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: RewindMetrics.minTapTarget)
                .contentShape(Rectangle())
                // Held, the logo winds the page back to the top like a tape. Five quick taps bring out the Game Boy.
                .gesture(HoldGesture(minimumDuration: 0.35) { _ in
                    container.whimsy.beginRewind()
                } onEnd: {
                    container.whimsy.endRewind()
                })
                .simultaneousGesture(TapGesture(count: 5).onEnded {
                    container.whimsy.toggleGameBoy()
                })
                .sensoryFeedback(.impact, trigger: container.whimsy.isRewinding)
                .sensoryFeedback(.success, trigger: container.whimsy.palette)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rewind, \(container.username)")
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        await container.syncNow()
                        await reload(forceRemote: true)
                    }
                } label: {
                    if isBusy {
                        DitherLoader(size: 18)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(isBusy)
                .accessibilityLabel(isBusy ? "Syncing" : "Sync library")
            }
        }
        .refreshIndicator(isActive: isBusy && hasLoadedOnce)
        .refreshable {
            await container.syncNow()
            await reload(forceRemote: true)
        }
        .task(id: "\(selectedRange.rawValue)-\(container.syncEngine.libraryRevision)") {
            await reload(forceRemote: false)
        }
        .sheet(item: $lightboxItem) { item in
            ArtworkLightboxSheet(urlString: item.url, title: item.title, subtitle: item.subtitle)
        }
    }

    private var isBusy: Bool {
        container.syncEngine.status.isSyncing || isRefreshingStats
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.snappy(duration: 0.3)) {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    // MARK: - Bands

    private var metricsGrid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                MetricCell(label: "Scrobbles", value: stats.totalListens.formatted())
                Rectangle().fill(RewindColor.rule).frame(width: 1)
                MetricCell(label: "Artists", value: stats.uniqueArtists.formatted())
            }
            EditorialRule()
            HStack(spacing: 0) {
                MetricCell(label: "Tracks", value: stats.uniqueTracks.formatted())
                Rectangle().fill(RewindColor.rule).frame(width: 1)
                MetricCell(
                    label: "Listening time",
                    value: RewindFormat.hours(fromMs: stats.totalListeningMs),
                    accent: true
                )
            }
            EditorialRule()
        }
    }

    private func nowPlayingFrame(_ track: NowPlayingTrack) -> some View {
        Button(action: openNowPlaying) {
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        AnimatedEqualizer(tint: .white, height: 12)
                        Text(track.isPaused ? "PAUSED" : "NOW PLAYING")
                            .font(RewindFont.monoLabelBold)
                            .foregroundStyle(Color.white)
                    }
                    Spacer()
                    Text(track.origin.badgeLabel)
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .frame(height: 36)
                .background(RewindColor.brand)

                EditorialRule()

                HStack(spacing: 14) {
                    CrumblingCover(track: track, request: { container.coverRequest($0, pixels: 56) }) {
                        DitheredArtworkView(
                            urlString: track.artworkURL,
                            pixelGrid: 56,
                            accentPlaceholder: true,
                            allowPressReveal: false
                        )
                    }
                    .frame(width: 68, height: 68)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.trackName)
                            .font(RewindFont.sectionTitle)
                            .foregroundStyle(RewindColor.ink)
                            .lineLimit(1)
                        Text(track.artistName)
                            .font(RewindFont.body)
                            .foregroundStyle(RewindColor.inkMuted)
                            .lineLimit(1)
                        if let album = track.releaseName, !album.isEmpty {
                            Text(album)
                                .font(RewindFont.monoSmall)
                                .foregroundStyle(RewindColor.inkSubtle)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RewindColor.inkSubtle)
                }
                .padding(RewindMetrics.gutter)
                .background(RewindColor.paper)

                if track.durationMs ?? 0 > 0 {
                    EditorialRule()
                    PlayheadView(track: track)
                        .padding(.horizontal, RewindMetrics.gutter)
                        .padding(.vertical, 8)
                        .background(RewindColor.paper)
                }

                EditorialRule()
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(track.isPaused ? "Paused" : "Now playing"), \(track.trackName) by \(track.artistName)"
        )
        .accessibilityHint("Opens Now Playing")
    }

    private func topArtistsBand(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top artists", trailingLabel: topLabel(stats.topArtists.count))
                .id(Section.artists)
            if stats.topArtists.isEmpty {
                EmptyBand(title: "No artists yet", message: "No listens recorded for this range.")
            } else {
                PagedSection(
                    items: stats.topArtists,
                    itemNoun: "artists",
                    onPageChange: { scroll(proxy, to: .artists) }
                ) { artists, offset in
                    EditorialRows(items: artists) { index, artist in
                        RankedArtistRow(
                            artist: artist,
                            rank: offset + index + 1,
                            peakPlays: stats.topArtists.first?.plays
                        )
                    }
                }
                .id("artists-\(selectedRange.rawValue)")
            }
            EditorialRule()
        }
    }

    private func topTracksBand(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top tracks", trailingLabel: topLabel(stats.topTracks.count))
                .id(Section.tracks)
            if stats.topTracks.isEmpty {
                EmptyBand(title: "No tracks yet", message: "No tracks recorded for this range.")
            } else {
                PagedSection(
                    items: stats.topTracks,
                    itemNoun: "tracks",
                    onPageChange: { scroll(proxy, to: .tracks) }
                ) { tracks, offset in
                    EditorialRows(items: tracks) { index, track in
                        RankedTrackRow(track: track, rank: offset + index + 1)
                    }
                }
                .id("tracks-\(selectedRange.rawValue)")
            }
            EditorialRule()
        }
    }

    private func topAlbumsBand(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top albums", trailingLabel: "Hold to reveal")
                .id(Section.albums)
            if stats.topAlbums.isEmpty {
                EmptyBand(title: "No albums yet", message: "No albums recorded for this range.")
            } else {
                PagedSection(
                    items: stats.topAlbums,
                    itemNoun: "albums",
                    onPageChange: { scroll(proxy, to: .albums) }
                ) { albums, offset in
                    AlbumGridView(albums: albums, ranked: true, rankOffset: offset)
                }
                .id("albums-\(selectedRange.rawValue)")
            }
            EditorialRule()
        }
    }

    private func recentBand(_ proxy: ScrollViewProxy) -> some View {
        let totalLabel: String = {
            if let remoteTotal = container.syncEngine.status.totalRemoteCount, remoteTotal > 0 {
                return "\(remoteTotal.formatted()) total"
            }
            return "\(container.syncEngine.status.syncedCount.formatted()) cached"
        }()
        return VStack(spacing: 0) {
            SectionBandHeader(title: "Recent scrobbles", trailingLabel: totalLabel)
                .id(Section.recent)
            if recent.isEmpty {
                EmptyBand(title: "Nothing cached yet", message: "Pull down to sync your scrobbles.")
            } else {
                PagedSection(
                    items: recent,
                    itemNoun: "scrobbles",
                    onPageChange: { scroll(proxy, to: .recent) }
                ) { listens, _ in
                    ListenListView(listens: listens, landings: landings) { url, title, subtitle in
                        lightboxItem = LightboxItem(url: url, title: title, subtitle: subtitle)
                    }
                }
            }
            EditorialRule()
        }
    }

    private func topLabel(_ count: Int) -> String? {
        count > 0 ? "Top \(count)" : nil
    }

    // MARK: - Loading

    private func reload(forceRemote: Bool) async {
        let depth = Self.chartDepth
        // 1. Always show cached data immediately (0ms) for instant switching between ranges.
        if let latest = try? await container.database.recentListens(limit: depth) {
            landings.update(latest)
            recent = latest
        }

        if container.isDemoMode {
            if let local = try? await container.database.computeStats(range: selectedRange, limit: depth) {
                stats = local
            }
            hasLoadedOnce = true
            return
        }

        if let cached = await container.syncEngine.cachedStats(range: selectedRange, limit: depth) {
            stats = cached
            hasLoadedOnce = true
        } else if stats.totalListens == 0,
                  let localFallback = try? await container.database.computeStats(range: selectedRange, limit: depth),
                  localFallback.totalListens > 0
        {
            stats = localFallback
            hasLoadedOnce = true
        }

        // 2. Refresh authoritative unified stats from Rewind server (ETag-cached) and persist locally.
        // Never replace cached authoritative stats with partial local counts if refresh fails.
        isRefreshingStats = true
        defer {
            isRefreshingStats = false
            hasLoadedOnce = true
        }
        if let remote = await container.syncEngine.refreshStats(
            username: container.username,
            range: selectedRange,
            limit: depth,
            force: forceRemote
        ) {
            stats = remote
        } else if stats.totalListens == 0,
                  let local = try? await container.database.computeStats(range: selectedRange, limit: depth)
        {
            stats = local
        }
    }
}
