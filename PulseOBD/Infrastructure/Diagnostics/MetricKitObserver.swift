import Foundation
import MetricKit

/// Subscribes to Apple MetricKit for real-world CPU, memory, hang, and crash diagnostics.
final class MetricKitObserver: NSObject, MXMetricManagerSubscriber, ObservableObject {
    @Published private(set) var lastDiagnosticSummary: String = "No MetricKit reports received yet."

    override init() {
        super.init()
        MXMetricManager.shared.add(self)
    }

    deinit {
        MXMetricManager.shared.remove(self)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        guard let latest = payloads.last else { return }
        let msg = "MetricKit payload \(latest.timeStampBegin.formatted(date: .abbreviated, time: .shortened))–\(latest.timeStampEnd.formatted(date: .omitted, time: .shortened))"
        Task { @MainActor in
            self.lastDiagnosticSummary = msg
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let latest = payloads.last else { return }
        let crashes = latest.crashDiagnostics?.count ?? 0
        let hangs = latest.hangDiagnostics?.count ?? 0
        let msg = "Diagnostic payload: \(crashes) crash(es), \(hangs) hang(s)"
        Task { @MainActor in
            self.lastDiagnosticSummary = msg
        }
    }
}
