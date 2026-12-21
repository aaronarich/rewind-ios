import SwiftUI

/// Dedicated native iOS Liquid Glass search tab powered by on-device SQLite FTS5.
struct SearchView: View {
    @Environment(AppContainer.self) private var container
    @State private var query: String = ""
    @State private var results: SearchResults = .empty

    var body: some View {
        ScrollView {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(RewindColor.accent)
                    Text("Instant offline search")
                        .font(RewindFont.sectionTitle)
                        .foregroundStyle(RewindColor.ink)
                    Text("Search across \(container.syncEngine.status.syncedCount.formatted()) locally mirrored scrobbles via SQLite FTS5.")
                        .font(RewindFont.caption)
                        .foregroundStyle(RewindColor.inkMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 72)
                .padding(.horizontal, 32)
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
                    .padding(.top, 48)
            } else {
                LazyVStack(spacing: 0) {
                    if !results.artists.isEmpty {
                        SectionBandHeader(title: "Artists", trailingLabel: "\(results.artists.count)")
                        ForEach(results.artists) { artist in
                            NavigationLink(value: LibraryRoute.artist(name: artist.artistName)) {
                                HStack(spacing: 12) {
                                    DitheredArtworkView(urlString: artist.artworkURL, pixelGrid: 32, allowPressReveal: false)
                                        .frame(width: 38, height: 38)
                                    Text(artist.artistName)
                                        .font(RewindFont.bodyMedium)
                                        .foregroundStyle(RewindColor.ink)
                                    Spacer()
                                    Text(RewindFormat.plays(artist.plays))
                                        .font(RewindFont.monoSmall)
                                        .foregroundStyle(RewindColor.inkMuted)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            EditorialRule(subtle: true)
                        }
                        EditorialRule()
                    }

                    if !results.albums.isEmpty {
                        SectionBandHeader(title: "Albums", trailingLabel: "\(results.albums.count)")
                        AlbumGridView(albums: results.albums)
                        EditorialRule()
                    }

                    if !results.tracks.isEmpty {
                        SectionBandHeader(title: "Tracks", trailingLabel: "\(results.tracks.count)")
                        ForEach(results.tracks) { track in
                            NavigationLink(value: LibraryRoute.track(artist: track.artistName, track: track.trackName)) {
                                HStack(spacing: 12) {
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
                                    Spacer()
                                    Text("\(track.plays)")
                                        .font(RewindFont.monoLabelBold)
                                        .foregroundStyle(RewindColor.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(RewindColor.brandSoft)
                                        .overlay(Rectangle().strokeBorder(RewindColor.accent, lineWidth: 1))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            EditorialRule(subtle: true)
                        }
                        EditorialRule()
                    }

                    if !results.listens.isEmpty {
                        SectionBandHeader(title: "Matching scrobbles", trailingLabel: "Latest \(results.listens.count)")
                        ForEach(results.listens) { listen in
                            NavigationLink(value: LibraryRoute.track(artist: listen.artistName, track: listen.trackName)) {
                                ListenRowView(listen: listen, timestampStyle: .full)
                            }
                            .buttonStyle(.plain)
                            EditorialRule(subtle: true)
                        }
                    }
                }
                .padding(.bottom, 32)
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Artists, albums, tracks…")
        .task(id: "\(query)-\(container.syncEngine.libraryRevision)") {
            // Debounce keystrokes: four FTS aggregate queries per character is wasted work.
            if !query.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
            }
            let found = (try? await container.database.searchLibrary(query)) ?? .empty
            guard !Task.isCancelled else { return }
            results = found
        }
    }
}
