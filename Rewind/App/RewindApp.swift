import BackgroundTasks
import SwiftUI

@main
struct RewindApp: App {
    nonisolated static let backgroundSyncTaskID = "dev.aarich.rewind.sync"

    @State private var container = AppContainer()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if container.isConfigured {
                    RootTabView()
                } else {
                    SetupView()
                }
            }
            .overlay { WhimsyOverlay(whimsy: container.whimsy) }
            .environment(container)
            .preferredColorScheme(container.appearance.colorScheme)
            .onOpenURL { url in
                _ = container.spotifyTracker.handleIncomingURL(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    Task { await container.handleForegroundEntry() }
                case .background:
                    container.handleBackgroundEntry()
                    Self.scheduleBackgroundSync()
                default:
                    break
                }
            }
            .task {
                if container.isConfigured {
                    await container.handleForegroundEntry()
                }
            }
        }
        .backgroundTask(.appRefresh(Self.backgroundSyncTaskID)) {
            await container.syncNow(fullResync: false)
            Self.scheduleBackgroundSync()
        }
    }

    nonisolated private static func scheduleBackgroundSync() {
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundSyncTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
