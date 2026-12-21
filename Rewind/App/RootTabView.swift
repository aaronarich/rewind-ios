import SwiftUI

/// Native iOS 26/27 Liquid Glass TabView with integrated Search tab and floating
/// Now Playing bottom accessory that collapses inline when scrolling.
struct RootTabView: View {
    enum TabID: Hashable {
        case overview
        case library
        case history
        case settings
        case search
    }

    @Environment(AppContainer.self) private var container
    @State private var selectedTab: TabID = .overview
    @State private var overviewPath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var historyPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var showNowPlayingSheet = false

    // One namespace per tab so an album tile visible in two tabs never produces two zoom sources.
    @Namespace private var overviewZoom
    @Namespace private var libraryZoom
    @Namespace private var historyZoom
    @Namespace private var searchZoom

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Overview", systemImage: "waveform.path.ecg", value: TabID.overview) {
                NavigationStack(path: $overviewPath) {
                    OverviewView {
                        showNowPlayingSheet = true
                    }
                    .navigationDestination(for: LibraryRoute.self) { route in
                        destinationView(for: route, zoom: overviewZoom)
                    }
                }
                .environment(\.zoomNamespace, overviewZoom)
            }

            Tab("Library", systemImage: "square.grid.2x2", value: TabID.library) {
                NavigationStack(path: $libraryPath) {
                    LibraryBrowseView()
                        .navigationDestination(for: LibraryRoute.self) { route in
                            destinationView(for: route, zoom: libraryZoom)
                        }
                }
                .environment(\.zoomNamespace, libraryZoom)
            }

            Tab("History", systemImage: "clock.arrow.circlepath", value: TabID.history) {
                NavigationStack(path: $historyPath) {
                    HistoryView()
                        .navigationDestination(for: LibraryRoute.self) { route in
                            destinationView(for: route, zoom: historyZoom)
                        }
                }
                .environment(\.zoomNamespace, historyZoom)
            }

            Tab("Settings", systemImage: "gearshape", value: TabID.settings) {
                NavigationStack {
                    SettingsView()
                }
            }

            Tab(value: TabID.search, role: .search) {
                NavigationStack(path: $searchPath) {
                    SearchView()
                        .navigationDestination(for: LibraryRoute.self) { route in
                            destinationView(for: route, zoom: searchZoom)
                        }
                        .environment(\.zoomNamespace, searchZoom)
                }
            }
        }
        .tint(RewindColor.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(NowPlayingBottomAccessoryModifier(track: container.nowPlaying.activeTrack) {
            showNowPlayingSheet = true
        })
        .sheet(isPresented: $showNowPlayingSheet) {
            if let track = container.nowPlaying.activeTrack {
                NowPlayingSheet(track: track) { route in
                    pushRoute(route)
                }
                .presentationDetents([.large])
            }
        }
    }

    @ViewBuilder
    private func destinationView(for route: LibraryRoute, zoom: Namespace.ID) -> some View {
        switch route {
        case .artist(let name, let year):
            ArtistDetailView(artistName: name, selectedYear: year)
        case .album(let artist, let release, let zoomSource):
            // Album tiles expand into their page; every other entry point uses the standard push.
            AlbumDetailView(artistName: artist, releaseName: release)
                .zoomDestination(id: zoomSource, in: zoom)
        case .track(let artist, let track):
            TrackDetailView(artistName: artist, trackName: track)
        }
    }

    private func pushRoute(_ route: LibraryRoute) {
        switch selectedTab {
        case .overview: overviewPath.append(route)
        case .library: libraryPath.append(route)
        case .history: historyPath.append(route)
        case .search: searchPath.append(route)
        case .settings:
            selectedTab = .overview
            overviewPath.append(route)
        }
    }
}

private struct NowPlayingBottomAccessoryModifier: ViewModifier {
    let track: NowPlayingTrack?
    let onTap: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: track != nil) {
                if let track {
                    NowPlayingBar(track: track, onTap: onTap)
                }
            }
        } else if let track {
            content.tabViewBottomAccessory {
                NowPlayingBar(track: track, onTap: onTap)
            }
        } else {
            content
        }
    }
}
