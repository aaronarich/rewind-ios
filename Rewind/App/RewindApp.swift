import BackgroundTasks
import SwiftUI

@main
struct RewindApp: App {
    nonisolated static let backgroundSyncTaskID = "dev.aarich.rewind.sync"
    nonisolated static let backgroundBackfillTaskID = "dev.aarich.rewind.backfill"

    @State private var container: AppContainer
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let appContainer = AppContainer()
        _container = State(initialValue: appContainer)
        Self.registerBackfillProcessingTask(container: appContainer)
    }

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
                    let needsBackfill = container.isConfigured && !container.isDemoMode && !container.syncEngine.status.isFullySynced
                    container.handleBackgroundEntry()
                    Self.scheduleBackgroundSync(needsArchiveBackfill: needsBackfill)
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
            await container.runBackgroundSync(maxBackfillRequests: 8)
            let needsBackfill = await MainActor.run {
                container.isConfigured && !container.isDemoMode && !container.syncEngine.status.isFullySynced
            }
            Self.scheduleBackgroundSync(needsArchiveBackfill: needsBackfill)
        }
    }

    nonisolated private static func registerBackfillProcessingTask(container: AppContainer) {
        struct UncheckedTaskBox: @unchecked Sendable {
            let task: BGProcessingTask
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.backgroundBackfillTaskID,
            using: nil
        ) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let box = UncheckedTaskBox(task: processingTask)
            let work = Task {
                await container.runBackgroundSync(maxBackfillRequests: 80)
                let needsMore = await MainActor.run {
                    container.isConfigured && !container.isDemoMode && !container.syncEngine.status.isFullySynced
                }
                Self.scheduleBackgroundSync(needsArchiveBackfill: needsMore)
                box.task.setTaskCompleted(success: !Task.isCancelled)
            }
            processingTask.expirationHandler = {
                work.cancel()
            }
        }
    }

    nonisolated private static func scheduleBackgroundSync(needsArchiveBackfill: Bool) {
        let refresh = BGAppRefreshTaskRequest(identifier: Self.backgroundSyncTaskID)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(refresh)

        if needsArchiveBackfill {
            let processing = BGProcessingTaskRequest(identifier: Self.backgroundBackfillTaskID)
            processing.requiresNetworkConnectivity = true
            processing.requiresExternalPower = false
            processing.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
            try? BGTaskScheduler.shared.submit(processing)
        }
    }
}
