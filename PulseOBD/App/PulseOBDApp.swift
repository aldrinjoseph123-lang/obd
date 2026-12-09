import SwiftUI
import BackgroundTasks

@main
struct PulseOBDApp: App {
    @StateObject private var session: SessionManager
    private let container: DependencyContainer

    @MainActor
    init() {
        let c = DependencyContainer()
        self.container = c
        _session = StateObject(wrappedValue: c.sessionManager)

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: SyncQueueRepository.backgroundTaskIdentifier,
            using: nil
        ) { task in
            guard let appRefresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let flushTask = Task {
                await c.sessionManager.performBackgroundSyncTask()
                appRefresh.setTaskCompleted(success: true)
            }
            appRefresh.expirationHandler = {
                flushTask.cancel()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            AppCoordinatorView(
                session: session,
                publisher: container.telemetryPublisher,
                tripRepository: container.tripRepository,
                replayController: container.replayController,
                bleManager: container.bleManager,
                metricKitObserver: container.metricKitObserver
            )
        }
    }
}
