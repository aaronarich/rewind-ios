import SwiftUI

enum ListenTimestampStyle {
    case relative
    case timeOnly
    case full

    func format(_ date: Date) -> String {
        switch self {
        case .relative: RewindFormat.relativeTime(from: date)
        case .timeOnly: RewindFormat.timeOnly(date)
        case .full: RewindFormat.dateTime(date)
        }
    }
}

/// Editorial listen row matching `ListenList.tsx`.
struct ListenRowView: View {
    let listen: Listen
    var timestampStyle: ListenTimestampStyle = .relative
    var onTapArtwork: ((String, String, String?) -> Void)? = nil

    var body: some View {
        HStack(spacing: RewindMetrics.rowSpacing) {
            DitheredArtworkView(
                urlString: listen.artworkURL,
                pixelGrid: 32,
                allowPressReveal: false
            )
            .frame(width: RewindMetrics.thumbnail, height: RewindMetrics.thumbnail)
            .onTapGesture {
                if let url = listen.artworkURL {
                    onTapArtwork?(url, listen.releaseName ?? listen.trackName, listen.artistName)
                }
            }
            // The cover only intercepts taps where it opens the lightbox; otherwise the whole
            // row (cover included) is one navigation target.
            .allowsHitTesting(onTapArtwork != nil && listen.artworkURL != nil)

            VStack(alignment: .leading, spacing: 3) {
                Text(listen.trackName)
                    .font(RewindFont.bodyMedium)
                    .foregroundStyle(RewindColor.ink)
                    .lineLimit(1)

                Text(subtitle)
                    .font(RewindFont.caption)
                    .foregroundStyle(RewindColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingColumn
        }
        .padding(.horizontal, RewindMetrics.gutter)
        .padding(.vertical, RewindMetrics.rowPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(listen.trackName) by \(listen.artistName)")
        .accessibilityValue(
            "\(timestampStyle.format(listen.playedAt)), \(RewindFormat.sourceLabel(listen.source).capitalized)"
        )
    }

    private var subtitle: String {
        if let release = listen.releaseName, !release.isEmpty {
            return "\(listen.artistName) · \(release)"
        }
        return listen.artistName
    }

    /// Two short right-aligned mono lines. A full date and time on one line would eat almost half
    /// the row, so `.full` splits them and the other styles pair the time with the source tag.
    @ViewBuilder
    private var trailingColumn: some View {
        VStack(alignment: .trailing, spacing: 4) {
            switch timestampStyle {
            case .full:
                Text(RewindFormat.dayOnly(listen.playedAt))
                    .font(RewindFont.monoSmall)
                    .foregroundStyle(RewindColor.inkMuted)
                Text(RewindFormat.timeOnly(listen.playedAt))
                    .font(RewindFont.monoSmall)
                    .foregroundStyle(RewindColor.inkSubtle)
            case .relative, .timeOnly:
                Text(timestampStyle.format(listen.playedAt))
                    .font(RewindFont.monoSmall)
                    .foregroundStyle(RewindColor.inkMuted)
                SourceTag(source: listen.source)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// 2-column square album cover grid matching `AlbumTile.tsx` with shared 1px editorial rules
/// and Bayer-dithered covers that dissolve on press. Tiles zoom into their album page.
struct AlbumGridView: View {
    let albums: [RankedAlbum]
    var ranked: Bool = false
    var rankOffset: Int = 0

    @Environment(\.zoomNamespace) private var zoomNamespace
    /// Unique per grid instance so the same album appearing on two screens of one navigation
    /// stack never produces two transition sources with the same identifier.
    @State private var gridID = UUID().uuidString

    private let columns = [
        GridItem(.flexible(), spacing: 1),
        GridItem(.flexible(), spacing: 1),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 1) {
            ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                let sourceID = "\(gridID)|\(album.id)"
                NavigationLink(
                    value: LibraryRoute.album(
                        artist: album.artistName,
                        release: album.releaseName,
                        zoomSource: zoomNamespace == nil ? nil : sourceID
                    )
                ) {
                    AlbumTileCard(album: album, rank: ranked ? rankOffset + index + 1 : nil)
                        .zoomSource(id: sourceID, in: zoomNamespace)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(album.releaseName) by \(album.artistName)")
                .accessibilityValue(RewindFormat.plays(album.plays))
                .accessibilityAddTraits(.isLink)
            }
            if albums.count % 2 == 1 {
                Rectangle()
                    .fill(RewindColor.paper)
                    .aspectRatio(1, contentMode: .fit)
            }
        }
        .background(RewindColor.rule)
    }
}

private struct AlbumTileCard: View {
    let album: RankedAlbum
    let rank: Int?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            DitheredArtworkView(
                urlString: album.artworkURL,
                pixelGrid: 112,
                showBorder: false,
                accentPlaceholder: true,
                allowPressReveal: true
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(0.86),
                    Color.black.opacity(0.28),
                    Color.clear,
                ],
                startPoint: .bottom,
                endPoint: .top
            )
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 2) {
                if let rank {
                    Text(String(format: "%02d", rank))
                        .font(RewindFont.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                Text(album.releaseName)
                    .font(RewindFont.bodyMedium)
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(album.artistName)
                    .font(RewindFont.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(1)
                Text(RewindFormat.plays(album.plays))
                    .font(RewindFont.monoSmall)
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.top, 2)
            }
            .padding(12)
            .allowsHitTesting(false)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
    }
}

/// Plays per calendar year bar chart matching `YearChart` in `LibraryParts.tsx`.
/// Preserves quiet years in between so listening gaps stay visible.
///
/// Up to seven years share the full width; longer histories scroll horizontally (starting at the
/// most recent year) so every bar keeps a 44pt-wide tap target and a legible label.
struct YearBarChartView: View {
    let years: [YearPlays]
    var selectedYear: Int? = nil
    var onSelectYear: ((Int?) -> Void)? = nil

    @Environment(\.bandPaint) private var paint

    private static let plotHeight: CGFloat = 112
    private static let valueLabelHeight: CGFloat = 16
    private static let fitLimit = 7

    var body: some View {
        if let first = years.first?.year {
            let currentYear = Calendar.current.component(.year, from: .now)
            let last = max(years.last?.year ?? currentYear, currentYear)
            let byYear = Dictionary(years.map { ($0.year, $0.plays) }, uniquingKeysWith: +)
            let span = Array(first...max(first, last))
            let peak = max(years.map(\.plays).max() ?? 1, 1)
            let scrolls = span.count > Self.fitLimit

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("Plays by year")
                        .font(RewindFont.sectionTitle)
                        .foregroundStyle(RewindColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let selectedYear {
                        Text(String(selectedYear))
                            .font(RewindFont.monoMetricBold)
                            .foregroundStyle(paint.accent)
                    }
                    Spacer(minLength: 8)
                    if let onSelectYear, selectedYear != nil {
                        TagButton(title: "All years", systemImage: "xmark") {
                            onSelectYear(nil)
                        }
                        .accessibilityLabel("Show all years")
                    } else {
                        Text(onSelectYear != nil ? "TAP A YEAR" : "PLAYS")
                            .font(RewindFont.monoSmall)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .frame(minHeight: 48)
                EditorialRule()

                Group {
                    if scrolls {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .bottom, spacing: 2) {
                                ForEach(span, id: \.self) { year in
                                    column(year: year, plays: byYear[year] ?? 0, peak: peak)
                                        .frame(width: RewindMetrics.minTapTarget)
                                }
                            }
                            .padding(.horizontal, RewindMetrics.gutter)
                        }
                        .defaultScrollAnchor(.trailing)
                    } else {
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(span, id: \.self) { year in
                                column(year: year, plays: byYear[year] ?? 0, peak: peak)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.horizontal, RewindMetrics.gutter)
                    }
                }
                .padding(.vertical, 12)

                EditorialRule()
            }
            .background(RewindColor.paper)
        }
    }

    private func column(year: Int, plays: Int, peak: Int) -> some View {
        let isSelected = selectedYear == year
        let isDimmed = selectedYear != nil && !isSelected
        let barMax = Self.plotHeight - Self.valueLabelHeight
        let barHeight = plays > 0 ? max(4, barMax * Double(plays) / Double(peak)) : 0

        let label = VStack(spacing: 4) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if plays > 0 {
                    Text(plays.formatted(.number.notation(.compactName)))
                        .font(isSelected ? RewindFont.monoMicroBold : RewindFont.monoMicro)
                        .monospacedDigit()
                        .foregroundStyle(
                            isSelected ? paint.accent : (isDimmed ? RewindColor.inkSubtle : RewindColor.ink)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Rectangle()
                        .fill(isDimmed ? RewindColor.inkSubtle.opacity(0.3) : paint.pop)
                        .frame(height: barHeight)
                }
            }
            .frame(height: Self.plotHeight)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                EditorialRule()
            }

            Text("’\(String(format: "%02d", year % 100))")
                .font(isSelected ? RewindFont.monoMicroBold : RewindFont.monoMicro)
                .foregroundStyle(isSelected ? paint.accent : RewindColor.inkMuted)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .background(isSelected ? paint.tint : Color.clear)
        .contentShape(Rectangle())

        // Only years that can actually filter the page are buttons. Read-only charts (album and
        // track pages) and empty years stay plain so they keep full-strength colour instead of
        // the washed-out disabled-button look.
        return Group {
            if let onSelectYear, plays > 0 {
                Button {
                    onSelectYear(isSelected ? nil : year)
                } label: {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(year))
                .accessibilityValue(RewindFormat.plays(plays))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint("Filters this page to \(String(year))")
            } else {
                label
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(year))
                    .accessibilityValue(RewindFormat.plays(plays))
            }
        }
    }
}

/// Ranked track rows with a play-proportion underline matching `TrackChart` in `LibraryParts.tsx`.
struct TrackRankingListView: View {
    let artist: String
    let tracks: [TrackPlays]
    var showAlbum: Bool = false
    /// Rank of the first row minus one, so paginated pages keep counting (11, 12, …).
    var rankOffset: Int = 0
    /// Play count the proportion bars are scaled against; defaults to this page's top track.
    var peakPlays: Int? = nil

    var body: some View {
        let peak = max(peakPlays ?? tracks.first?.plays ?? 1, 1)
        VStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                let rank = rankOffset + index + 1
                NavigationLink(value: LibraryRoute.track(artist: artist, track: track.trackName)) {
                    VStack(spacing: 0) {
                        HStack(spacing: RewindMetrics.rowSpacing) {
                            RankLabel(rank: rank)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.trackName)
                                    .font(RewindFont.bodyMedium)
                                    .foregroundStyle(RewindColor.ink)
                                    .lineLimit(1)
                                if showAlbum, let album = track.releaseName, !album.isEmpty {
                                    Text(album)
                                        .font(RewindFont.caption)
                                        .foregroundStyle(RewindColor.inkMuted)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if let ms = track.durationMs {
                                Text(RewindFormat.durationMs(ms))
                                    .font(RewindFont.monoSmall)
                                    .monospacedDigit()
                                    .foregroundStyle(RewindColor.inkMuted)
                            }

                            PlayCountBadge(plays: track.plays)
                        }
                        .padding(.horizontal, RewindMetrics.gutter)
                        .padding(.vertical, RewindMetrics.rowPadding)
                        .frame(minHeight: RewindMetrics.minTapTarget)

                        ProportionBar(value: track.plays, peak: peak, height: 2, track: RewindColor.subtleRule)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Number \(rank), \(track.trackName)")
                .accessibilityValue(RewindFormat.plays(track.plays))
                .accessibilityAddTraits(.isLink)
            }
        }
    }
}
