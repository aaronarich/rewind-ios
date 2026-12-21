import SwiftUI

/// One artist in a ranking: rank, cover, name, play count, and a bar scaled to the top artist.
/// Shared by Overview, Library, and Search so the three screens can never drift apart.
struct RankedArtistRow: View {
    let artist: RankedArtist
    var rank: Int? = nil
    /// Plays of the #1 artist in the full list; omit to hide the proportion bar.
    var peakPlays: Int? = nil

    var body: some View {
        NavigationLink(value: LibraryRoute.artist(name: artist.artistName)) {
            HStack(spacing: RewindMetrics.rowSpacing) {
                if let rank {
                    RankLabel(rank: rank)
                }
                DitheredArtworkView(urlString: artist.artworkURL, pixelGrid: 32, allowPressReveal: false)
                    .frame(width: RewindMetrics.thumbnail, height: RewindMetrics.thumbnail)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(artist.artistName)
                            .font(RewindFont.bodyMedium)
                            .foregroundStyle(RewindColor.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(RewindFormat.plays(artist.plays))
                            .font(RewindFont.monoSmall)
                            .monospacedDigit()
                            .foregroundStyle(RewindColor.inkMuted)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    if let peakPlays {
                        ProportionBar(value: artist.plays, peak: peakPlays)
                    }
                }
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.vertical, RewindMetrics.rowPadding)
            .frame(minHeight: RewindMetrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rank.map { "Number \($0), \(artist.artistName)" } ?? artist.artistName)
        .accessibilityValue(RewindFormat.plays(artist.plays))
        .accessibilityAddTraits(.isLink)
    }
}

/// One track in a cross-artist ranking: rank, cover, title, artist, play-count badge.
struct RankedTrackRow: View {
    let track: RankedTrack
    var rank: Int? = nil

    var body: some View {
        NavigationLink(value: LibraryRoute.track(artist: track.artistName, track: track.trackName)) {
            HStack(spacing: RewindMetrics.rowSpacing) {
                if let rank {
                    RankLabel(rank: rank)
                }
                DitheredArtworkView(urlString: track.artworkURL, pixelGrid: 32, allowPressReveal: false)
                    .frame(width: RewindMetrics.thumbnail, height: RewindMetrics.thumbnail)

                VStack(alignment: .leading, spacing: 3) {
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

                PlayCountBadge(plays: track.plays)
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.vertical, RewindMetrics.rowPadding)
            .frame(minHeight: RewindMetrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (rank.map { "Number \($0), " } ?? "") + "\(track.trackName) by \(track.artistName)"
        )
        .accessibilityValue(RewindFormat.plays(track.plays))
        .accessibilityAddTraits(.isLink)
    }
}

/// A single play on the Track page. Every row there is the same song, so the row leads with
/// *when* it was played instead of repeating the title and artist fifty times.
struct PlayRowView: View {
    let listen: Listen

    var body: some View {
        HStack(spacing: RewindMetrics.rowSpacing) {
            DitheredArtworkView(urlString: listen.artworkURL, pixelGrid: 32, allowPressReveal: false)
                .frame(width: RewindMetrics.thumbnail, height: RewindMetrics.thumbnail)

            VStack(alignment: .leading, spacing: 3) {
                Text(listen.playedAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                    .font(RewindFont.bodyMedium)
                    .foregroundStyle(RewindColor.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(RewindFont.caption)
                    .foregroundStyle(RewindColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            SourceTag(source: listen.source)
        }
        .padding(.horizontal, RewindMetrics.gutter)
        .padding(.vertical, RewindMetrics.rowPadding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Played \(RewindFormat.dateTime(listen.playedAt))")
        .accessibilityValue(RewindFormat.sourceLabel(listen.source).capitalized)
    }

    private var subtitle: String {
        let time = RewindFormat.timeOnly(listen.playedAt)
        if let release = listen.releaseName, !release.isEmpty {
            return "\(time) · \(release)"
        }
        return time
    }
}

/// Hairline-bordered mono tag naming where a play came from.
struct SourceTag: View {
    let source: String

    var body: some View {
        Text(RewindFormat.sourceLabel(source))
            .font(RewindFont.monoMicro)
            .foregroundStyle(RewindColor.inkSubtle)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .overlay(Rectangle().strokeBorder(RewindColor.subtleRule, lineWidth: 1))
    }
}
