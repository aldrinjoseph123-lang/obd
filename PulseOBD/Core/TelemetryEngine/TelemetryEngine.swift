import Foundation
import SwiftUI
import QuartzCore

struct TelemetrySnapshot: Equatable, Sendable {
    var values: [String: Double] = [:]
    var peaks: [String: Double] = [:]
    var history: [String: [Double]] = [:]
    var samplingHz: Double = 0
    var droppedSamples: Int = 0
    var carStatus: CarStatus = CarStatus()
    var lastUpdated: Date = .distantPast
}

/// Actor that ingests decoded OBD readings at the transport rate and swaps atomic double-buffered snapshots
/// without blocking the UI thread.
actor TelemetryEngine {
    private var snapshot = TelemetrySnapshot()
    nonisolated let doubleBuffer = AtomicDoubleBuffer<TelemetrySnapshot>(initial: TelemetrySnapshot())
    private var sampleCountInWindow = 0
    private var windowStart = Date()

    func reset() {
        snapshot = TelemetrySnapshot()
        doubleBuffer.writeAndSwap(snapshot)
        sampleCountInWindow = 0
        windowStart = Date()
    }

    func resetPeaks() {
        snapshot.peaks.removeAll()
        doubleBuffer.writeAndSwap(snapshot)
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
        doubleBuffer.writeAndSwap(snapshot)
    }

    func incrementDroppedSample() {
        snapshot.droppedSamples += 1
        doubleBuffer.writeAndSwap(snapshot)
    }

    func currentSnapshot() -> TelemetrySnapshot {
        snapshot
    }
}

/// MainActor VSync-locked UI bridge reading `AtomicDoubleBuffer` on `CADisplayLink` ticks
/// and performing frame-delta-aware exponential smoothing (0% blocking I/O on the UI thread).
@MainActor
final class TelemetryPublisher: NSObject, ObservableObject {
    @Published private(set) var snapshot = TelemetrySnapshot()

    private let engine: TelemetryEngine
    private var displayLink: CADisplayLink?
    private var lastFrameTimestamp: CFTimeInterval = 0
    private var interpolatedValues: [String: Double] = [:]
    private var lastSeenTargetUpdate: Date = .distantPast
    var enableVSyncInterpolation: Bool = true

    init(engine: TelemetryEngine) {
        self.engine = engine
        super.init()
    }

    func startCoalescing(intervalNs: UInt64 = 0) {
        guard displayLink == nil else { return }
        lastFrameTimestamp = 0
        let link = CADisplayLink(target: self, selector: #selector(onVSync(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stopCoalescing() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTimestamp = 0
    }

    func refreshImmediately() async {
        let latest = await engine.currentSnapshot()
        interpolatedValues = latest.values
        snapshot = latest
    }

    @objc private func onVSync(_ link: CADisplayLink) {
        let dt: Double
        if lastFrameTimestamp == 0 {
            dt = 1.0 / 60.0
        } else {
            dt = max(0.001, min(0.1, link.timestamp - lastFrameTimestamp))
        }
        lastFrameTimestamp = link.timestamp

        let target = engine.doubleBuffer.readLatest()
        stepInterpolation(dt: dt, target: target)
    }

    /// Frame-delta-aware exponential smoothing step (isolated for deterministic XCTest verification).
    func stepInterpolation(dt: Double, target: TelemetrySnapshot) {
        guard target.lastUpdated != .distantPast else { return }

        if !enableVSyncInterpolation {
            if target.lastUpdated != lastSeenTargetUpdate || target.peaks != snapshot.peaks {
                lastSeenTargetUpdate = target.lastUpdated
                interpolatedValues = target.values
                snapshot = target
            }
            return
        }

        let alpha = 1.0 - exp(-dt * 14.0)
        var changed = (target.lastUpdated != lastSeenTargetUpdate) || (target.peaks != snapshot.peaks)
        for (key, targetVal) in target.values {
            if key == "C:n_gear" {
                // Discrete gear values snap cleanly
                interpolatedValues[key] = targetVal
            } else if let cur = interpolatedValues[key] {
                let next = cur + (targetVal - cur) * alpha
                if abs(next - cur) > 0.0005 { changed = true }
                interpolatedValues[key] = abs(targetVal - next) < 0.001 ? targetVal : next
            } else {
                interpolatedValues[key] = targetVal
                changed = true
            }
        }

        if changed {
            lastSeenTargetUpdate = target.lastUpdated
            var published = target
            published.values = interpolatedValues
            snapshot = published
        }
    }
}
