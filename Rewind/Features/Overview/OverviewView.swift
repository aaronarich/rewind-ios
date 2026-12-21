import SwiftUI

struct LightboxItem: Identifiable {
    let id = UUID()
    let url: String
    let title: String
    let subtitle: String?
}

/// Rewind Overview screen matching `ListeningReport.tsx` with Liquid Glass range switcher
/// and instantaneous local SQLite aggregation.
struct OverviewView: View {
    @Environment(AppContainer.self) private var container
    @State private var selectedRange: StatsRange = .days30
    @State private var stats: ListeningStats = .empty
    @State private var recent: [Listen] = []
    @State private var isRefreshingStats = false
    @State private var lightboxItem: LightboxItem?

    let openNowPlaying: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // Liquid Glass time range pill bar
                GlassRangeBar(selection: $selectedRange)
                    .padding(.top, 4)

                EditorialRule()

                // Band 1: 2x2 Metrics Grid (Scrobbles, Artists, Tracks, Listening Time)
                metricsGrid

                // Inline Now Playing band when active
                if let active = container.nowPlaying.activeTrack {
                    nowPlayingFrame(active)
                }

                // Band 2: Top Artists
                topArtistsBand

                // Band 3: Top Tracks
                topTracksBand

                // Band 4: Top Albums (2-column Bayer-dithered square grid)
                topAlbumsBand

                // Band 5: Recent Scrobbles
                recentBand
            }
            .padding(.bottom, 32)
        }
        .background(RewindColor.paper)
        .navigationTitle("Rewind")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    BrandMark(size: .sm)
                    Text("REWIND")
                        .font(RewindFont.mono(13, bold: true))
                        .tracking(1.2)
                        .foregroundStyle(RewindColor.ink)
                    if !container.username.isEmpty {
                        Text("@\(container.username)")
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.accent)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        await container.syncNow()
                        await reload(forceRemote: true)
                    }
                } label: {
                    if container.syncEngine.status.isSyncing || isRefreshingStats {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .medium))
                    }
                }
                .accessibilityLabel("Sync library")
            }
        }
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
                        AnimatedEqualizer(tint: .white, height: 11)
                        Text(track.isPaused ? "PAUSED" : "NOW PLAYING")
                            .font(RewindFont.monoLabelBold)
                            .foregroundStyle(Color.white)
                    }
                    Spacer()
                    Text(track.origin.badgeLabel)
                        .font(RewindFont.monoSmall)
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(RewindColor.brand)

                EditorialRule()

                HStack(spacing: 14) {
                    DitheredArtworkView(
                        urlString: track.artworkURL,
                        pixelGrid: 56,
                        accentPlaceholder: true,
                        allowPressReveal: false
                    )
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
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(RewindColor.inkSubtle)
                }
                .padding(16)
                .background(RewindColor.paper)

                EditorialRule()
            }
        }
        .buttonStyle(.plain)
    }

    private var topArtistsBand: some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top artists", trailingLabel: "Plays")
            if stats.topArtists.isEmpty {
                emptyPlaceholder("No listens recorded for this range yet.")
            } else {
                let maxPlays = max(stats.topArtists.first?.plays ?? 1, 1)
                VStack(spacing: 14) {
                    ForEach(Array(stats.topArtists.enumerated()), id: \.element.id) { index, artist in
                        NavigationLink(value: LibraryRoute.artist(name: artist.artistName)) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(RewindFont.monoSmall)
                                        .foregroundStyle(RewindColor.inkSubtle)
                                        .frame(width: 22, alignment: .leading)
                                    Text(artist.artistName)
                                        .font(RewindFont.bodyMedium)
                                        .foregroundStyle(RewindColor.ink)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(artist.plays.formatted())
                                        .font(RewindFont.monoMetric)
                                        .monospacedDigit()
                                        .foregroundStyle(RewindColor.ink)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(RewindColor.brandSoft)
                                        Rectangle()
                                            .fill(RewindColor.brand)
                                            .frame(width: max(8, geo.size.width * (Double(artist.plays) / Double(maxPlays))))
                                    }
                                }
                                .frame(height: 7)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            EditorialRule()
        }
    }

    private var topTracksBand: some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top tracks", trailingLabel: "Plays")
            if stats.topTracks.isEmpty {
                emptyPlaceholder("No tracks recorded for this range yet.")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(stats.topTracks.enumerated()), id: \.element.id) { index, track in
                        NavigationLink(value: LibraryRoute.track(artist: track.artistName, track: track.trackName)) {
                            HStack(spacing: 12) {
                                Text(String(format: "%02d", index + 1))
                                    .font(RewindFont.monoSmall)
                                    .foregroundStyle(RewindColor.inkSubtle)
                                    .frame(width: 22, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.trackName)
                                        .font(RewindFont.bodyMedium)
                                        .foregroundStyle(RewindColor.ink)
                                        .lineLimit(1)
                                    Text(track.artistName)
                                        .font(RewindFont.caption)
                                        .foregroundStyle(RewindColor.inkMuted)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text("\(track.plays)")
                                    .font(RewindFont.monoLabelBold)
                                    .monospacedDigit()
                                    .foregroundStyle(RewindColor.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(RewindColor.brandSoft)
                                    .overlay(Rectangle().strokeBorder(RewindColor.accent, lineWidth: 1))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < stats.topTracks.count - 1 {
                            EditorialRule(subtle: true)
                        }
                    }
                }
            }
            EditorialRule()
        }
    }

    private var topAlbumsBand: some View {
        VStack(spacing: 0) {
            SectionBandHeader(title: "Top albums", trailingLabel: "Hold to reveal")
            if stats.topAlbums.isEmpty {
                emptyPlaceholder("No albums recorded for this range yet.")
            } else {
                AlbumGridView(albums: Array(stats.topAlbums.prefix(8)), ranked: true)
            }
            EditorialRule()
        }
    }

    private var recentBand: some View {
        let totalLabel: String = {
            if let remoteTotal = container.syncEngine.status.totalRemoteCount, remoteTotal > 0 {
                return "\(remoteTotal.formatted()) total"
            }
            return "\(container.syncEngine.status.syncedCount.formatted()) cached"
        }()
        return VStack(spacing: 0) {
            SectionBandHeader(title: "Recent scrobbles", trailingLabel: totalLabel)
            if recent.isEmpty {
                emptyPlaceholder("No scrobbles cached yet. Pull down to sync.")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, listen in
                        NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                            ListenRowView(listen: listen) { url, title, subtitle in
                                lightboxItem = LightboxItem(url: url, title: title, subtitle: subtitle)
                            }
                        }
                        .buttonStyle(.plain)
                        if index < recent.count - 1 {
                            EditorialRule(subtle: true)
                        }
                    }
                }
            }
        }
    }

    private func emptyPlaceholder(_ message: String) -> some View {
        Text(message)
            .font(RewindFont.body)
            .foregroundStyle(RewindColor.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
    }

    private func reload(forceRemote: Bool) async {
        // 1. Always show cached data immediately (0ms) for instant switching between ranges.
        if let latest = try? await container.database.recentListens(limit: 20) {
            recent = latest
        }

        if container.isDemoMode {
            if let local = try? await container.database.computeStats(range: selectedRange, limit: 10) {
                stats = local
            }
            return
        }

        if let cached = await container.syncEngine.cachedStats(range: selectedRange, limit: 10) {
            stats = cached
        } else if let localFallback = try? await container.database.computeStats(range: selectedRange, limit: 10),
                  stats.totalListens == 0
        {
            stats = localFallback
        }

        // 2. Refresh authoritative unified stats from Rewind server (ETag-cached) and persist locally.
        // Never replace cached authoritative stats with partial local counts if refresh fails.
        isRefreshingStats = true
        defer { isRefreshingStats = false }
        if let remote = await container.syncEngine.refreshStats(
            username: container.username,
            range: selectedRange,
            limit: 10,
            force: forceRemote
        ) {
            stats = remote
        } else if stats.totalListens == 0,
                  let local = try? await container.database.computeStats(range: selectedRange, limit: 10)
        {
            stats = local
        }
    }
}
