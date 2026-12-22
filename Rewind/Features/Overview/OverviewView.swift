import SwiftUI

struct LightboxItem: Identifiable {
    let id = UUID()
    let url: String
    let title: String
    let subtitle: String?
}

/// Rewind Overview screen with tactile Family.co cards, sliding range switcher,
/// spilled-tape cassette pull-to-refresh, and playful pixel whimsy.
struct OverviewView: View {
    @Environment(AppContainer.self) private var container
    @SceneStorage("overview_range") private var selectedRange: StatsRange = .days30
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
            CassetteRefreshScrollView(
                onRefresh: {
                    await container.syncNow()
                    await reload(forceRemote: true)
                },
                accentColor: RewindColor.brand
            ) {
                LazyVStack(spacing: RewindMetrics.sectionSpacing) {
                    RangeSwitcherBar(selection: $selectedRange)

                    ArchiveSyncBanner(status: container.syncEngine.status)

                    metricsGrid

                    if let active = container.nowPlaying.activeTrack {
                        nowPlayingCard(active)
                    }

                    if !hasLoadedOnce && stats.totalListens == 0 {
                        FamilyCard {
                            LoadingBand(label: "Loading your listening")
                        }
                    } else {
                        topArtistsBand(proxy).band(.red)
                        topTracksBand(proxy).band(.green)
                        topAlbumsBand(proxy).band(.last)
                        recentBand(proxy).band(.lead)
                    }
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .padding(.top, 8)
                .padding(.bottom, 28)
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
                    Text("Rewind")
                        .font(RewindFont.sectionTitle)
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
                    Group {
                        if isBusy {
                            DitherLoader(size: 16)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(RewindColor.ink)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(RewindColor.card, in: Circle())
                    .overlay(Circle().strokeBorder(RewindColor.rule, lineWidth: 1))
                    .frame(minWidth: RewindMetrics.minTapTarget, minHeight: RewindMetrics.minTapTarget)
                    .contentShape(Circle())
                }
                .buttonStyle(TactilePressStyle())
                .disabled(isBusy)
                .accessibilityLabel(isBusy ? "Syncing" : "Sync library")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .refreshIndicator(isActive: isBusy && hasLoadedOnce)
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
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    // MARK: - Cards

    private var metricsGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MetricCell(
                    label: "Scrobbles",
                    value: stats.totalListens.formatted(),
                    systemImage: "waveform"
                )
                MetricCell(
                    label: "Artists",
                    value: stats.uniqueArtists.formatted(),
                    systemImage: "person.2.fill"
                )
            }
            HStack(spacing: 10) {
                MetricCell(
                    label: "Tracks",
                    value: stats.uniqueTracks.formatted(),
                    systemImage: "music.note"
                )
                MetricCell(
                    label: "Listening time",
                    value: RewindFormat.hours(fromMs: stats.totalListeningMs),
                    systemImage: "clock.fill",
                    accent: true
                )
            }
        }
    }

    private func nowPlayingCard(_ track: NowPlayingTrack) -> some View {
        Button(action: openNowPlaying) {
            FamilyCard(padding: RewindMetrics.cardPadding) {
                VStack(spacing: 12) {
                    HStack {
                        HStack(spacing: 6) {
                            AnimatedEqualizer(tint: BandPaint.lead.pop, height: 11)
                            Text(track.isPaused ? "Paused" : "Now playing")
                                .font(RewindFont.eyebrow)
                                .foregroundStyle(BandPaint.lead.accent)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(BandPaint.lead.soft, in: Capsule())

                        Spacer()

                        Text(track.origin.badgeLabel)
                            .font(RewindFont.monoMicroBold)
                            .foregroundStyle(RewindColor.inkMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RewindColor.surface, in: Capsule())
                    }

                    HStack(spacing: 14) {
                        CrumblingCover(
                            track: track,
                            cornerRadius: 12,
                            request: { container.coverRequest($0, pixels: 56) }
                        ) {
                            DitheredArtworkView(
                                urlString: track.artworkURL,
                                pixelGrid: 56,
                                cornerRadius: 12,
                                accentPlaceholder: true,
                                allowPressReveal: false
                            )
                        }
                        .frame(width: 64, height: 64)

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
                                    .font(RewindFont.caption)
                                    .foregroundStyle(RewindColor.inkSubtle)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(RewindColor.inkSubtle)
                    }

                    if track.durationMs ?? 0 > 0 {
                        EditorialRule(subtle: true)
                        PlayheadView(track: track)
                    }
                }
            }
        }
        .buttonStyle(TactilePressStyle(scale: 0.985))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(track.isPaused ? "Paused" : "Now playing"), \(track.trackName) by \(track.artistName)"
        )
        .accessibilityHint("Opens Now Playing")
    }

    private func topArtistsBand(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            VStack(spacing: 0) {
                SectionBandHeader(title: "Top artists", trailingLabel: topLabel(stats.topArtists.count))
                    .id(Section.artists)
                if stats.topArtists.isEmpty {
                    EmptyBand(
                        title: "No artists yet",
                        message: "No listens recorded for this range.",
                        systemImage: "person.2"
                    )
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
            }
        }
    }

    private func topTracksBand(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            VStack(spacing: 0) {
                SectionBandHeader(title: "Top tracks", trailingLabel: topLabel(stats.topTracks.count))
                    .id(Section.tracks)
                if stats.topTracks.isEmpty {
                    EmptyBand(
                        title: "No tracks yet",
                        message: "No tracks recorded for this range.",
                        systemImage: "music.note"
                    )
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
            }
        }
    }

    private func topAlbumsBand(_ proxy: ScrollViewProxy) -> some View {
        FamilyCard {
            VStack(spacing: 0) {
                SectionBandHeader(title: "Top albums", trailingLabel: "Hold to reveal")
                    .id(Section.albums)
                if stats.topAlbums.isEmpty {
                    EmptyBand(
                        title: "No albums yet",
                        message: "No albums recorded for this range.",
                        systemImage: "square.stack"
                    )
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
            }
        }
    }

    private func recentBand(_ proxy: ScrollViewProxy) -> some View {
        let totalLabel: String = {
            if let remoteTotal = container.syncEngine.status.totalRemoteCount, remoteTotal > 0 {
                return "\(remoteTotal.formatted()) total"
            }
            return "\(container.syncEngine.status.syncedCount.formatted()) cached"
        }()
        return FamilyCard {
            VStack(spacing: 0) {
                SectionBandHeader(title: "Recent scrobbles", trailingLabel: totalLabel)
                    .id(Section.recent)
                if recent.isEmpty {
                    EmptyBand(
                        title: "Nothing cached yet",
                        message: "Pull down to wind the cassette and sync.",
                        systemImage: "waveform"
                    )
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
            }
        }
    }

    private func topLabel(_ count: Int) -> String? {
        count > 0 ? "Top \(count)" : nil
    }

    // MARK: - Loading

    private func reload(forceRemote: Bool) async {
        let depth = Self.chartDepth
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
