import Foundation

@MainActor
final class DependencyContainer {
    let bleManager: LiveBLEManager
    let telemetryEngine: TelemetryEngine
    let telemetryPublisher: TelemetryPublisher
    let tripRepository: TripRepository
    let replayController: ReplayController
    let metricKitObserver: MetricKitObserver
    let syncQueue: SyncQueueRepository
    let notificationManager: SafetyNotificationManager
    let sessionManager: SessionManager

    init() {
        let ble = LiveBLEManager()
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        let repo = TripRepository()
        let replay = ReplayController(telemetryEngine: engine, telemetryPublisher: publisher)
        let metricKit = MetricKitObserver()
        let syncQueue = SyncQueueRepository()
        let notificationManager = SafetyNotificationManager()
        let session = SessionManager(
            bleManager: ble,
            telemetryEngine: engine,
            telemetryPublisher: publisher,
            tripRepository: repo,
            replayController: replay,
            metricKitObserver: metricKit,
            syncQueue: syncQueue,
            notificationManager: notificationManager
        )

        self.bleManager = ble
        self.telemetryEngine = engine
        self.telemetryPublisher = publisher
        self.tripRepository = repo
        self.replayController = replay
        self.metricKitObserver = metricKit
        self.syncQueue = syncQueue
        self.notificationManager = notificationManager
        self.sessionManager = session
    }
}
