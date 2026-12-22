import SwiftUI

/// Dedicated instant offline search tab powered by on-device SQLite FTS5,
/// presenting color-coded `FamilyCard` groups with interactive pagination.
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
                VStack(spacing: RewindMetrics.sectionSpacing) {
                    ArchiveSyncBanner(status: container.syncEngine.status)

                    if trimmedQuery.isEmpty {
                        FamilyCard {
                            EmptyBand(
                                title: "Instant offline search",
                                message: "Search across \(container.syncEngine.status.syncedCount.formatted()) locally mirrored scrobbles.",
                                systemImage: "magnifyingglass"
                            )
                        }
                        .padding(.top, 20)
                    } else if results.isEmpty {
                        if isSearching {
                            FamilyCard {
                                LoadingBand(label: "Searching")
                            }
                        } else {
                            ContentUnavailableView.search(text: query)
                                .padding(.top, 36)
                        }
                    } else {
                        resultsList(proxy)
                    }
                }
                .padding(.horizontal, RewindMetrics.gutter)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .background(RewindColor.paper)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Artists, albums, tracks…"
        )
        .task(id: "\(query)-\(container.syncEngine.libraryRevision)-\(container.syncEngine.archiveRevision)") {
            guard !trimmedQuery.isEmpty else {
                results = .empty
                isSearching = false
                return
            }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let found = (try? await container.database.searchLibrary(query)) ?? .empty
            guard !Task.isCancelled else { return }
            results = found
            isSearching = false
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to section: Section) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            proxy.scrollTo(section, anchor: .top)
        }
    }

    private func resultsList(_ proxy: ScrollViewProxy) -> some View {
        LazyVStack(spacing: RewindMetrics.sectionSpacing) {
            if !results.artists.isEmpty {
                FamilyCard {
                    VStack(spacing: 0) {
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
                    }
                }
                .band(.red)
            }

            if !results.albums.isEmpty {
                FamilyCard {
                    VStack(spacing: 0) {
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
                    }
                }
                .band(.last)
            }

            if !results.tracks.isEmpty {
                FamilyCard {
                    VStack(spacing: 0) {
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
                    }
                }
                .band(.green)
            }

            if !results.listens.isEmpty {
                FamilyCard {
                    VStack(spacing: 0) {
                        SectionBandHeader(title: "Matching scrobbles", trailingLabel: "Latest \(results.listens.count)")
                            .id(Section.listens)
                        PagedSection(
                            items: results.listens,
                            itemNoun: "scrobbles",
                            onPageChange: { scroll(proxy, to: .listens) }
                        ) { listens, _ in
                            ListenListView(listens: listens, timestampStyle: .full)
                        }
                    }
                }
                .band(.lead)
            }
        }
        .id(results.query)
    }
}
