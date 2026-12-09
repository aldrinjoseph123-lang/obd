import Foundation
import SwiftUI

struct TelemetrySnapshot: Equatable, Sendable {
    var values: [String: Double] = [:]
    var peaks: [String: Double] = [:]
    var history: [String: [Double]] = [:]
    var samplingHz: Double = 0
    var droppedSamples: Int = 0
    var carStatus: CarStatus = CarStatus()
    var lastUpdated: Date = .distantPast
}

/// Actor that ingests decoded OBD readings at the transport rate and produces coalesced UI snapshots.
actor TelemetryEngine {
    private var snapshot = TelemetrySnapshot()
    private var sampleCountInWindow = 0
    private var windowStart = Date()

    func reset() {
        snapshot = TelemetrySnapshot()
        sampleCountInWindow = 0
        windowStart = Date()
    }

    func resetPeaks() {
        snapshot.peaks.removeAll()
    }

    func ingest(_ readings: [DecodedReading]) {
        guard !readings.isEmpty else { return }
        let now = Date()
        for r in readings {
            guard r.value.isFinite else {
                snapshot.droppedSamples += 1
                continue
            }
            snapshot.values[r.sensorId] = r.value
            if let prevPeak = snapshot.peaks[r.sensorId] {
                if r.value > prevPeak { snapshot.peaks[r.sensorId] = r.value }
            } else {
                snapshot.peaks[r.sensorId] = r.value
            }
            var arr = snapshot.history[r.sensorId, default: []]
            arr.append(r.value)
            if arr.count > 120 {
                arr.removeFirst(arr.count - 120)
            }
            snapshot.history[r.sensorId] = arr
        }

        // Derive boost from MAP - Baro automatically whenever MAP updates
        if let map = snapshot.values["01:0B"] {
            let baro = snapshot.values["01:33"] ?? 101.3
            let boost = map - baro
            snapshot.values["derived:boost"] = boost
            if let prev = snapshot.peaks["derived:boost"] {
                if boost > prev { snapshot.peaks["derived:boost"] = boost }
            } else {
                snapshot.peaks["derived:boost"] = boost
            }
            var arr = snapshot.history["derived:boost", default: []]
            arr.append(boost)
            if arr.count > 120 { arr.removeFirst(arr.count - 120) }
            snapshot.history["derived:boost"] = arr
        }

        let speed = snapshot.values["01:0D"] ?? 0
        let throttle = snapshot.values["01:11"] ?? 0
        snapshot.carStatus.parked = speed < 1.5
        snapshot.carStatus.handbrake = speed < 1.5
        snapshot.carStatus.brake = throttle < 5.0 && speed > 5.0

        sampleCountInWindow += 1
        let elapsed = now.timeIntervalSince(windowStart)
        if elapsed >= 0.5 {
            snapshot.samplingHz = Double(sampleCountInWindow) / elapsed
            sampleCountInWindow = 0
            windowStart = now
        }
        snapshot.lastUpdated = now
    }

    func incrementDroppedSample() {
        snapshot.droppedSamples += 1
    }

    func currentSnapshot() -> TelemetrySnapshot {
        snapshot
    }
}

/// MainActor UI bridge that coalesces telemetry updates to ~12 Hz so SwiftUI never refreshes on every BLE packet.
@MainActor
final class TelemetryPublisher: ObservableObject {
    @Published private(set) var snapshot = TelemetrySnapshot()
    private let engine: TelemetryEngine
    private var coalescingTask: Task<Void, Never>?

    init(engine: TelemetryEngine) {
        self.engine = engine
    }

    func startCoalescing(intervalNs: UInt64 = 83_000_000) {
        guard coalescingTask == nil else { return }
        coalescingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let latest = await self.engine.currentSnapshot()
                if latest.lastUpdated != self.snapshot.lastUpdated || latest.peaks != self.snapshot.peaks {
                    self.snapshot = latest
                }
                try? await Task.sleep(nanoseconds: intervalNs)
            }
        }
    }

    func stopCoalescing() {
        coalescingTask?.cancel()
        coalescingTask = nil
    }

    func refreshImmediately() async {
        snapshot = await engine.currentSnapshot()
    }
}
