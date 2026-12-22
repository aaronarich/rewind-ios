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

/// Playful, scannable listen row with rounded Bayer cover and clean two-line trailing timestamp.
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
            .allowsHitTesting(onTapArtwork != nil && listen.artworkURL != nil)

            VStack(alignment: .leading, spacing: 2) {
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
        .padding(.horizontal, RewindMetrics.cardPadding)
        .padding(.vertical, RewindMetrics.rowPadding)
        .frame(minHeight: RewindMetrics.minTapTarget)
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

/// 2-column tactile rounded album cover grid with Bayer-dithered covers that dissolve on press
/// and zoom seamlessly into `AlbumDetailView`.
struct AlbumGridView: View {
    let albums: [RankedAlbum]
    var ranked: Bool = false
    var rankOffset: Int = 0

    @Environment(\.zoomNamespace) private var zoomNamespace
    @State private var gridID = UUID().uuidString

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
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
                .buttonStyle(TactilePressStyle(scale: 0.975))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(album.releaseName) by \(album.artistName)")
                .accessibilityValue(RewindFormat.plays(album.plays))
                .accessibilityAddTraits(.isLink)
            }
        }
        .padding(.horizontal, RewindMetrics.cardPadding)
        .padding(.bottom, RewindMetrics.cardPadding)
        .padding(.top, 4)
    }
}

private struct AlbumTileCard: View {
    let album: RankedAlbum
    let rank: Int?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RewindMetrics.tileRadius, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            DitheredArtworkView(
                urlString: album.artworkURL,
                pixelGrid: 112,
                cornerRadius: RewindMetrics.tileRadius,
                showBorder: false,
                accentPlaceholder: true,
                placeholderIconOffsetY: -24,
                allowPressReveal: true
            )

            LinearGradient(
                colors: [
                    Color.black.opacity(0.84),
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
                        .font(RewindFont.monoMicroBold)
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.38), in: Capsule())
                        .padding(.bottom, 2)
                }
                Text(album.releaseName)
                    .font(RewindFont.bodyMedium)
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(album.artistName)
                    .font(RewindFont.caption)
                    .foregroundStyle(Color.white.opacity(0.86))
                    .lineLimit(1)
                Text(RewindFormat.plays(album.plays))
                    .font(RewindFont.monoSmall)
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.top, 2)
            }
            .padding(12)
            .allowsHitTesting(false)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(RewindColor.rule, lineWidth: 1))
    }
}

/// Plays per calendar year bar chart inside a `FamilyCard`, with rounded pill-topped bars
/// and spring selection states.
struct YearBarChartView: View {
    let years: [YearPlays]
    var selectedYear: Int? = nil
    var onSelectYear: ((Int?) -> Void)? = nil

    @Environment(\.bandPaint) private var paint

    private static let plotHeight: CGFloat = 116
    private static let valueLabelHeight: CGFloat = 18
    private static let fitLimit = 7

    var body: some View {
        if let first = years.first?.year {
            let currentYear = Calendar.current.component(.year, from: .now)
            let last = max(years.last?.year ?? currentYear, currentYear)
            let byYear = Dictionary(years.map { ($0.year, $0.plays) }, uniquingKeysWith: +)
            let span = Array(first...max(first, last))
            let peak = max(years.map(\.plays).max() ?? 1, 1)
            let scrolls = span.count > Self.fitLimit

            FamilyCard {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(paint.pop)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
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
                            Text(onSelectYear != nil ? "Tap a year" : "Plays")
                                .font(RewindFont.monoSmall)
                                .foregroundStyle(RewindColor.inkMuted)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(RewindColor.surface, in: Capsule())
                        }
                    }
                    .padding(.horizontal, RewindMetrics.cardPadding)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    Group {
                        if scrolls {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .bottom, spacing: 4) {
                                    ForEach(span, id: \.self) { year in
                                        column(year: year, plays: byYear[year] ?? 0, peak: peak)
                                            .frame(width: RewindMetrics.minTapTarget)
                                    }
                                }
                                .padding(.horizontal, RewindMetrics.cardPadding)
                            }
                            .defaultScrollAnchor(.trailing)
                        } else {
                            HStack(alignment: .bottom, spacing: 6) {
                                ForEach(span, id: \.self) { year in
                                    column(year: year, plays: byYear[year] ?? 0, peak: peak)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.horizontal, RewindMetrics.cardPadding)
                        }
                    }
                    .padding(.bottom, 14)
                    .padding(.top, 4)
                }
            }
        }
    }

    private func column(year: Int, plays: Int, peak: Int) -> some View {
        let isSelected = selectedYear == year
        let isDimmed = selectedYear != nil && !isSelected
        let barMax = Self.plotHeight - Self.valueLabelHeight
        let barHeight = plays > 0 ? max(6, barMax * Double(plays) / Double(peak)) : 0

        let label = VStack(spacing: 6) {
            VStack(spacing: 4) {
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
                    UnevenRoundedRectangle(
                        topLeadingRadius: 6,
                        bottomLeadingRadius: 2,
                        bottomTrailingRadius: 2,
                        topTrailingRadius: 6,
                        style: .continuous
                    )
                    .fill(isDimmed ? RewindColor.inkSubtle.opacity(0.28) : paint.pop)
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
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .background(
            isSelected ? paint.tint : Color.clear,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .contentShape(Rectangle())

        return Group {
            if let onSelectYear, plays > 0 {
                Button {
                    onSelectYear(isSelected ? nil : year)
                } label: {
                    label
                }
                .buttonStyle(TactilePressStyle(scale: 0.95))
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

/// Ranked track rows with a clean rounded proportion bar underneath each track.
struct TrackRankingListView: View {
    let artist: String
    let tracks: [TrackPlays]
    var showAlbum: Bool = false
    var rankOffset: Int = 0
    var peakPlays: Int? = nil

    var body: some View {
        let peak = max(peakPlays ?? tracks.first?.plays ?? 1, 1)
        VStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                let rank = rankOffset + index + 1
                NavigationLink(value: LibraryRoute.track(artist: artist, track: track.trackName)) {
                    VStack(spacing: 6) {
                        HStack(spacing: RewindMetrics.rowSpacing) {
                            RankLabel(rank: rank)

                            VStack(alignment: .leading, spacing: 2) {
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

                        ProportionBar(value: track.plays, peak: peak, height: 3, track: RewindColor.surface)
                            .padding(.leading, RewindMetrics.rankWidth + RewindMetrics.rowSpacing)
                    }
                    .padding(.horizontal, RewindMetrics.cardPadding)
                    .padding(.vertical, RewindMetrics.rowPadding)
                    .frame(minHeight: RewindMetrics.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Number \(rank), \(track.trackName)")
                .accessibilityValue(RewindFormat.plays(track.plays))
                .accessibilityAddTraits(.isLink)

                if index < tracks.count - 1 {
                    EditorialRule(subtle: true)
                        .padding(.leading, RewindMetrics.cardPadding)
                }
            }
        }
    }
}
