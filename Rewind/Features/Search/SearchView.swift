import SwiftUI

/// Dedicated native iOS Liquid Glass search tab powered by on-device SQLite FTS5.
///
/// Results are grouped, and each group pages through its matches in small steps so all four
/// groups stay reachable without one long list pushing the others off screen.
struct SearchView: View {
    @Environment(AppContainer.self) private var container
    @State private var query: String = ""
    @State private var results: SearchResults = .empty
    @State private var isSearching = false

    private enum Section: Hashable {
        case artists, albums, tracks, listens
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if trimmedQuery.isEmpty {
                    EmptyBand(
                        title: "Instant offline search",
                        message: "Search across \(container.syncEngine.status.syncedCount.formatted()) locally mirrored scrobbles.",
                        systemImage: "magnifyingglass"
                    )
                    .padding(.top, 48)
                } else if results.isEmpty {
                    if isSearching {
                        LoadingBand(label: "Searching")
                    } else {
                        ContentUnavailableView.search(text: query)
                            .padding(.top, 48)
                    }
                } else {
                    resultsList(proxy)
                }
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Search")
        // Pinned open: with the automatic drawer the field starts hidden under the title, which
        // leaves a search tab with nothing to type into until the user discovers the pull-down.
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Artists, albums, tracks…"
        )
        .task(id: "\(query)-\(container.syncEngine.libraryRevision)") {
            guard !trimmedQuery.isEmpty else {
                results = .empty
                isSearching = false
                return
            }
            isSearching = true
            // Debounce keystrokes: four FTS aggregate queries per character is wasted work.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let found = (try? await container.database.searchLibrary(query)) ?? .empty
            guard !Task.isCancelled else { return }
            results = found
            isSearching = false
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.snappy(duration: 0.3)) {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    private func resultsList(_ proxy: ScrollViewProxy) -> some View {
        LazyVStack(spacing: 0) {
            if !results.artists.isEmpty {
                Group {
                    SectionBandHeader(title: "Artists", trailingLabel: "\(results.artists.count)")
                        .id(Section.artists)
                    PagedSection(
                        items: results.artists,
                        pageSize: 5,
                        itemNoun: "artists",
                        onPageChange: { scroll(proxy, to: .artists) }
                    ) { artists, _ in
                        EditorialRows(items: artists) { _, artist in
                            RankedArtistRow(artist: artist)
                        }
                    }
                    EditorialRule()
                }
                .band(.red)
            }

            if !results.albums.isEmpty {
                Group {
                    SectionBandHeader(title: "Albums", trailingLabel: "\(results.albums.count)")
                        .id(Section.albums)
                    PagedSection(
                        items: results.albums,
                        pageSize: 4,
                        itemNoun: "albums",
                        onPageChange: { scroll(proxy, to: .albums) }
                    ) { albums, _ in
                        AlbumGridView(albums: albums)
                    }
                    EditorialRule()
                }
                .band(.last)
            }

            if !results.tracks.isEmpty {
                Group {
                    SectionBandHeader(title: "Tracks", trailingLabel: "\(results.tracks.count)")
                        .id(Section.tracks)
                    PagedSection(
                        items: results.tracks,
                        pageSize: 5,
                        itemNoun: "tracks",
                        onPageChange: { scroll(proxy, to: .tracks) }
                    ) { tracks, _ in
                        EditorialRows(items: tracks) { _, track in
                            RankedTrackRow(track: track)
                        }
                    }
                    EditorialRule()
                }
                .band(.green)
            }

            if !results.listens.isEmpty {
                Group {
                    SectionBandHeader(title: "Matching scrobbles", trailingLabel: "Latest \(results.listens.count)")
                        .id(Section.listens)
                    PagedSection(
                        items: results.listens,
                        itemNoun: "scrobbles",
                        onPageChange: { scroll(proxy, to: .listens) }
                    ) { listens, _ in
                        ListenListView(listens: listens, timestampStyle: .full)
                    }
                    EditorialRule()
                }
                .band(.lead)
            }
        }
        .padding(.bottom, 32)
        // New query → every group starts back on its first page.
        .id(results.query)
    }
}
