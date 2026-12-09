import SwiftUI

@main
struct PulseOBDApp: App {
    @StateObject private var session: SessionManager
    private let container: DependencyContainer

    @MainActor
    init() {
        let c = DependencyContainer()
        self.container = c
        _session = StateObject(wrappedValue: c.sessionManager)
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
