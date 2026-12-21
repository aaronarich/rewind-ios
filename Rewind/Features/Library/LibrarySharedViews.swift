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
        HStack(spacing: 12) {
            DitheredArtworkView(
                urlString: listen.artworkURL,
                pixelGrid: 32,
                allowPressReveal: false
            )
            .frame(width: 42, height: 42)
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

                HStack(spacing: 4) {
                    Text(listen.artistName)
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.inkMuted)
                        .lineLimit(1)
                    if let release = listen.releaseName, !release.isEmpty {
                        Text("·")
                            .font(RewindFont.caption)
                            .foregroundStyle(RewindColor.inkSubtle)
                        Text(release)
                            .font(RewindFont.caption)
                            .foregroundStyle(RewindColor.inkSubtle)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 3) {
                Text(timestampStyle.format(listen.playedAt))
                    .font(RewindFont.monoSmall)
                    .monospacedDigit()
                    .foregroundStyle(RewindColor.inkMuted)
                    .lineLimit(1)

                Text(listen.source)
                    .font(RewindFont.mono(9))
                    .foregroundStyle(RewindColor.inkSubtle)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(Rectangle().strokeBorder(RewindColor.subtleRule, lineWidth: 1))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(listen.trackName) by \(listen.artistName)")
        .accessibilityValue("\(timestampStyle.format(listen.playedAt)), \(listen.source)")
    }
}

/// 2-column square album cover grid matching `AlbumTile.tsx` with shared 1px editorial rules
/// and Bayer-dithered covers that dissolve on press.
struct AlbumGridView: View {
    let albums: [RankedAlbum]
    var ranked: Bool = false
    var rankOffset: Int = 0

    private let columns = [
        GridItem(.flexible(), spacing: 1),
        GridItem(.flexible(), spacing: 1),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 1) {
            ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                NavigationLink(value: LibraryRoute.album(artist: album.artistName, release: album.releaseName)) {
                    AlbumTileCard(album: album, rank: ranked ? rankOffset + index + 1 : nil)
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
struct YearBarChartView: View {
    let years: [YearPlays]
    var selectedYear: Int? = nil
    var onSelectYear: ((Int?) -> Void)? = nil

    var body: some View {
        if let first = years.first?.year {
            let currentYear = Calendar.current.component(.year, from: .now)
            let last = max(years.last?.year ?? currentYear, currentYear)
            let byYear = Dictionary(uniqueKeysWithValues: years.map { ($0.year, $0.plays) })
            let span = Array(first...last)
            let peak = max(years.map(\.plays).max() ?? 1, 1)

            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 6) {
                        Text("Plays by year")
                            .font(RewindFont.sectionTitle)
                            .foregroundStyle(RewindColor.ink)
                        if let selectedYear {
                            Text(String(selectedYear))
                                .font(RewindFont.monoMetric)
                                .foregroundStyle(RewindColor.accent)
                        }
                    }
                    Spacer()
                    if let onSelectYear, selectedYear != nil {
                        Button("ALL YEARS") {
                            onSelectYear(nil)
                        }
                        .font(RewindFont.monoLabel)
                        .foregroundStyle(RewindColor.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RewindColor.brandSoft)
                        .overlay(Rectangle().strokeBorder(RewindColor.accent, lineWidth: 1))
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .padding(.vertical, -8)
                        .accessibilityLabel("Show all years")
                    } else {
                        Text(onSelectYear != nil ? "TAP A YEAR" : "PLAYS")
                            .font(RewindFont.monoLabel)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                EditorialRule()

                HStack(alignment: .bottom, spacing: span.count > 12 ? 2 : 5) {
                    ForEach(span, id: \.self) { year in
                        let plays = byYear[year] ?? 0
                        let isSelected = selectedYear == year
                        let isDimmed = selectedYear != nil && !isSelected
                        let ratio = Double(plays) / Double(peak)
                        let showLabel = isSelected || span.count <= 10 || ((last - year) % 2 == 0)

                        Button {
                            guard let onSelectYear, plays > 0 else { return }
                            onSelectYear(isSelected ? nil : year)
                        } label: {
                            VStack(spacing: 4) {
                                GeometryReader { geo in
                                    VStack(spacing: 2) {
                                        Spacer(minLength: 0)
                                        if plays > 0 {
                                            Text("\(plays)")
                                                .font(RewindFont.mono(8, bold: isSelected))
                                                .monospacedDigit()
                                                .foregroundStyle(
                                                    isSelected ? RewindColor.accent : (isDimmed ? RewindColor.inkSubtle : RewindColor.ink)
                                                )
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.6)
                                            Rectangle()
                                                .fill(isDimmed ? RewindColor.inkSubtle.opacity(0.3) : RewindColor.brand)
                                                .frame(height: max(4, (geo.size.height - 14) * ratio))
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                }
                                .frame(height: 112)
                                .overlay(alignment: .bottom) {
                                    EditorialRule()
                                }

                                Text("’\(String(format: "%02d", year % 100))")
                                    .font(RewindFont.mono(9, bold: isSelected))
                                    .foregroundStyle(isSelected ? RewindColor.accent : RewindColor.inkMuted)
                                    .opacity(showLabel ? 1 : 0)
                            }
                            .padding(.vertical, 4)
                            .background(isSelected ? RewindColor.brandTint : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .disabled(onSelectYear == nil || plays == 0)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(year))
                        .accessibilityValue(RewindFormat.plays(plays))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityHint(onSelectYear != nil && plays > 0 ? "Filters this page to \(String(year))" : "")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 12)

                EditorialRule()
            }
            .background(RewindColor.paper)
        }
    }
}

/// Ranked track rows with cobalt play-proportion underline matching `TrackChart` in `LibraryParts.tsx`.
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
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", rank))
                                .font(RewindFont.monoSmall)
                                .monospacedDigit()
                                .foregroundStyle(RewindColor.inkSubtle)
                                .frame(minWidth: 22, alignment: .leading)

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

                            Text("\(track.plays)")
                                .font(RewindFont.monoLabelBold)
                                .monospacedDigit()
                                .foregroundStyle(RewindColor.accent)
                                .frame(minWidth: 34)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(RewindColor.brandSoft)
                                .overlay(Rectangle().strokeBorder(RewindColor.accent, lineWidth: 1))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        Rectangle()
                            .fill(RewindColor.subtleRule)
                            .frame(height: 2)
                            .overlay(alignment: .leading) {
                                Rectangle()
                                    .fill(RewindColor.brand)
                                    .scaleEffect(
                                        x: min(1, Double(track.plays) / Double(peak)),
                                        anchor: .leading
                                    )
                            }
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
