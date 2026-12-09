import SwiftUI

@main
struct PulseOBDApp: App {
    private let container = DependencyContainer()

    var body: some Scene {
        WindowGroup {
            AppCoordinatorView(
                session: container.sessionManager,
                publisher: container.telemetryPublisher,
                tripRepository: container.tripRepository,
                replayController: container.replayController,
                bleManager: container.bleManager,
                metricKitObserver: container.metricKitObserver
            )
        }
    }
}
