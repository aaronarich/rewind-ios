import SwiftUI
import UIKit

/// Main app shell with a crisp, opaque Family.co-inspired bottom tab dock and docked
/// Now Playing capsule — completely replacing iOS 26/27's blurry Liquid Glass tab bar.
struct RootTabView: View {
    enum TabID: String, CaseIterable, Hashable, Identifiable {
        case overview
        case library
        case history
        case search
        case settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: "Overview"
            case .library: "Library"
            case .history: "History"
            case .search: "Search"
            case .settings: "Settings"
            }
        }

        var icon: String {
            switch self {
            case .overview: "waveform.path.ecg"
            case .library: "square.grid.2x2"
            case .history: "clock.arrow.circlepath"
            case .search: "magnifyingglass"
            case .settings: "gearshape"
            }
        }

        var activeIcon: String {
            switch self {
            case .overview: "waveform.path.ecg"
            case .library: "square.grid.2x2.fill"
            case .history: "clock.arrow.circlepath"
            case .search: "magnifyingglass"
            case .settings: "gearshape.fill"
            }
        }

        var paint: BandPaint {
            switch self {
            case .overview: .lead
            case .library: .red
            case .history: .green
            case .search: .last
            case .settings: .lead
            }
        }
    }

    @Environment(AppContainer.self) private var container
    @State private var selectedTab: TabID = .overview
    @State private var overviewPath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var historyPath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var showNowPlayingSheet = false

    @Namespace private var overviewZoom
    @Namespace private var libraryZoom
    @Namespace private var historyZoom
    @Namespace private var searchZoom

    init() {
        Self.configureNavigationBarAppearance()
    }

    var body: some View {
        VStack(spacing: 0) {
            // The active NavigationStack fills the exact viewport above `FamilyTabBar`,
            // so scrollable content and bottom pagers never slide behind the dock.
            ZStack(alignment: .bottom) {
                activeTabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentMargins(
                        .bottom,
                        container.nowPlaying.activeTrack == nil ? 0 : 72,
                        for: .scrollContent
                    )

                if let track = container.nowPlaying.activeTrack {
                    NowPlayingBar(track: track) {
                        showNowPlayingSheet = true
                    }
                    .padding(.horizontal, RewindMetrics.gutter)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: container.nowPlaying.activeTrack != nil)

            FamilyTabBar(selectedTab: $selectedTab) { tab in
                handleTabSelection(tab)
            }
        }
        .background(RewindColor.paper)
        .tint(RewindColor.ink)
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
    private var activeTabContent: some View {
        switch selectedTab {
        case .overview:
            NavigationStack(path: $overviewPath) {
                OverviewView {
                    showNowPlayingSheet = true
                }
                .navigationDestination(for: LibraryRoute.self) { route in
                    destinationView(for: route, zoom: overviewZoom)
                }
            }
            .environment(\.zoomNamespace, overviewZoom)

        case .library:
            NavigationStack(path: $libraryPath) {
                LibraryBrowseView()
                    .navigationDestination(for: LibraryRoute.self) { route in
                        destinationView(for: route, zoom: libraryZoom)
                    }
            }
            .environment(\.zoomNamespace, libraryZoom)

        case .history:
            NavigationStack(path: $historyPath) {
                HistoryView()
                    .navigationDestination(for: LibraryRoute.self) { route in
                        destinationView(for: route, zoom: historyZoom)
                    }
            }
            .environment(\.zoomNamespace, historyZoom)

        case .search:
            NavigationStack(path: $searchPath) {
                SearchView()
                    .navigationDestination(for: LibraryRoute.self) { route in
                        destinationView(for: route, zoom: searchZoom)
                    }
            }
            .environment(\.zoomNamespace, searchZoom)

        case .settings:
            NavigationStack {
                SettingsView()
            }
        }
    }

    private func handleTabSelection(_ tab: TabID) {
        if selectedTab == tab {
            switch tab {
            case .overview: overviewPath = NavigationPath()
            case .library: libraryPath = NavigationPath()
            case .history: historyPath = NavigationPath()
            case .search: searchPath = NavigationPath()
            case .settings: break
            }
        } else {
            selectedTab = tab
        }
    }

    @ViewBuilder
    private func destinationView(for route: LibraryRoute, zoom: Namespace.ID) -> some View {
        switch route {
        case .artist(let name, let year):
            ArtistDetailView(artistName: name, selectedYear: year)
        case .album(let artist, let release, let zoomSource):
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

    /// Ensures navigation bars use warm opaque paper surfaces and legible high-contrast Space Grotesk titles.
    private static func configureNavigationBarAppearance() {
        let inkColor = UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? 0xF5F4F1 : 0x171717)
        }
        let paperColor = UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? 0x0E0E10 : 0xF7F6F3)
        }
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = paperColor
        navAppearance.shadowColor = .clear
        navAppearance.titleTextAttributes = [
            .foregroundColor: inkColor,
            .font: UIFont(name: "SpaceGrotesk-SemiBold", size: 17)
                ?? UIFont.systemFont(ofSize: 17, weight: .semibold),
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: inkColor,
            .font: UIFont(name: "SpaceGrotesk-Bold", size: 30)
                ?? UIFont.systemFont(ofSize: 30, weight: .bold),
        ]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
    }
}

/// Crisp, opaque, tactile Family.co-inspired bottom tab dock with a sliding colored highlight pill.
private struct FamilyTabBar: View {
    @Binding var selectedTab: RootTabView.TabID
    let onSelect: (RootTabView.TabID) -> Void

    @Namespace private var pillNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            EditorialRule()

            HStack(spacing: 4) {
                ForEach(RootTabView.TabID.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        withAnimation(
                            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.30, dampingFraction: 0.78)
                        ) {
                            onSelect(tab)
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: isSelected ? tab.activeIcon : tab.icon)
                                .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? tab.paint.accent : RewindColor.inkMuted)
                            Text(tab.title)
                                .font(RewindFont.sans(11, weight: isSelected ? .semibold : .medium, relativeTo: .caption2))
                                .foregroundStyle(isSelected ? RewindColor.ink : RewindColor.inkMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 50)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(tab.paint.soft)
                                    .matchedGeometryEffect(id: "active-tab-pill", in: pillNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePressStyle(scale: 0.94))
                    .accessibilityIdentifier("tab-\(tab.rawValue)")
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
        .background(RewindColor.card.ignoresSafeArea(edges: .bottom))
        .shadow(
            color: colorScheme == .light ? Color.black.opacity(0.05) : Color.clear,
            radius: 10,
            x: 0,
            y: -3
        )
        .sensoryFeedback(.selection, trigger: selectedTab)
    }
}
