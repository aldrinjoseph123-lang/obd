import Foundation

struct DeltaTelemetryTick: Codable, Equatable, Sendable {
    let seq: Int
    let tsOffsetMs: Int64
    let isKeyframe: Bool
    let deltas: [String: Double]
}

struct HysteresisSpec: Codable, Equatable, Sendable {
    let sensorId: String
    let isHighAlert: Bool
    let triggerThreshold: Double
    let clearThreshold: Double
    let sustainSeconds: TimeInterval
    let title: String
    let recommendedAction: String
}

struct ActiveAnomalyState: Identifiable, Equatable, Sendable {
    var id: String { spec.sensorId + (spec.isHighAlert ? "_hi" : "_lo") }
    let spec: HysteresisSpec
    let triggeredAt: Date
    var currentValue: Double
}

/// Applies per-parameter median filtering, deadband thresholding, sustain windows, hysteresis reset bands,
/// and delta-compressed snapshot generation with 30-second keyframes.
actor SignalConditioner {
    private var fuelWindow: [Double] = []
    private var lastEmitted: [String: Double] = [:]
    private var lastKeyframeAt: Date = .distantPast
    private var sessionStartedAt: Date = Date()
    private var tickSeq: Int = 0

    private var breachStartedAt: [String: Date] = [:]
    private var activeAnomalies: [String: ActiveAnomalyState] = [:]
    private var clearStartedAt: [String: Date] = [:]

    func reset(now: Date = Date()) {
        fuelWindow.removeAll()
        lastEmitted.removeAll()
        lastKeyframeAt = .distantPast
        sessionStartedAt = now
        tickSeq = 0
        breachStartedAt.removeAll()
        activeAnomalies.removeAll()
        clearStartedAt.removeAll()
    }

    static func deadband(for sensorId: String) -> Double {
        switch sensorId {
        case "01:0C": return 20.0       // RPM
        case "01:0D": return 1.0        // km/h
        case "01:2F": return 1.0        // Fuel %
        case "01:05", "C:n_oil", "01:5C", "C:n_dct1", "C:n_dct2", "01:0F", "01:46": return 1.0 // °C
        case "01:42": return 0.1        // Volts
        case "derived:boost", "C:n_tp": return 0.5 // kPa
        default: return 0.25
        }
    }

    static let defaultHysteresisSpecs: [HysteresisSpec] = [
        HysteresisSpec(
            sensorId: "01:2F", isHighAlert: false,
            triggerThreshold: 15.0, clearThreshold: 22.0, sustainSeconds: 10.0,
            title: "Low fuel",
            recommendedAction: "Plan a refueling stop soon."
        ),
        HysteresisSpec(
            sensorId: "01:05", isHighAlert: true,
            triggerThreshold: 108.0, clearThreshold: 103.0, sustainSeconds: 12.0,
            title: "Coolant running hot",
            recommendedAction: "Ease off throttle and monitor coolant temperature."
        ),
        HysteresisSpec(
            sensorId: "C:n_oil", isHighAlert: true,
            triggerThreshold: 126.0, clearThreshold: 120.0, sustainSeconds: 12.0,
            title: "Engine oil hot",
            recommendedAction: "Take a cool-down lap or reduce engine load."
        ),
        HysteresisSpec(
            sensorId: "01:42", isHighAlert: false,
            triggerThreshold: 12.2, clearThreshold: 12.8, sustainSeconds: 8.0,
            title: "Charging voltage low",
            recommendedAction: "Have the battery and alternator checked."
        )
    ]

    /// Conditions raw readings (median filter on fuel slosh + per-channel deadband) and returns a delta tick (or 30s keyframe).
    func ingest(
        _ readings: [DecodedReading],
        now: Date = Date()
    ) -> (conditioned: [DecodedReading], deltaTick: DeltaTelemetryTick?, anomalies: [ActiveAnomalyState]) {
        var conditioned: [DecodedReading] = []
        var deltas: [String: Double] = [:]

        let isKeyframe = now.timeIntervalSince(lastKeyframeAt) >= 30.0
        if isKeyframe {
            lastKeyframeAt = now
        }

        for var r in readings {
            guard r.value.isFinite else { continue }

            // Fuel slosh rejection via 7-sample rolling median filter
            if r.sensorId == "01:2F" {
                fuelWindow.append(r.value)
                if fuelWindow.count > 7 { fuelWindow.removeFirst(fuelWindow.count - 7) }
                let sorted = fuelWindow.sorted()
                let median = sorted[sorted.count / 2]
                r = DecodedReading(sensorId: r.sensorId, value: median, rawBytes: r.rawBytes, unit: r.unit, timestamp: r.timestamp)
            }

            conditioned.append(r)
            let db = Self.deadband(for: r.sensorId)
            let prev = lastEmitted[r.sensorId]
            if isKeyframe || prev == nil || abs(r.value - (prev ?? 0)) >= db {
                lastEmitted[r.sensorId] = r.value
                deltas[r.sensorId] = r.value
            }

            evaluateHysteresis(sensorId: r.sensorId, value: r.value, now: now)
        }

        if isKeyframe {
            for (k, v) in lastEmitted where deltas[k] == nil {
                deltas[k] = v
            }
        }

        var tick: DeltaTelemetryTick?
        if !deltas.isEmpty {
            tickSeq += 1
            let offsetMs = Int64(max(0, now.timeIntervalSince(sessionStartedAt) * 1000.0))
            tick = DeltaTelemetryTick(seq: tickSeq, tsOffsetMs: offsetMs, isKeyframe: isKeyframe, deltas: deltas)
        }

        return (conditioned, tick, Array(activeAnomalies.values))
    }

    private func evaluateHysteresis(sensorId: String, value: Double, now: Date) {
        // Ignore initial 5s engine-cranking sag for battery voltage
        if sensorId == "01:42" && now.timeIntervalSince(sessionStartedAt) < 5.0 {
            return
        }

        for spec in Self.defaultHysteresisSpecs where spec.sensorId == sensorId {
            let key = spec.sensorId + (spec.isHighAlert ? "_hi" : "_lo")
            let isBreached = spec.isHighAlert ? (value >= spec.triggerThreshold) : (value <= spec.triggerThreshold)
            let isCleared = spec.isHighAlert ? (value <= spec.clearThreshold) : (value >= spec.clearThreshold)

            if activeAnomalies[key] != nil {
                activeAnomalies[key]?.currentValue = value
                if isCleared {
                    if let cStart = clearStartedAt[key] {
                        if now.timeIntervalSince(cStart) >= 5.0 || sensorId == "01:2F" {
                            activeAnomalies.removeValue(forKey: key)
                            clearStartedAt.removeValue(forKey: key)
                            breachStartedAt.removeValue(forKey: key)
                        }
                    } else {
                        clearStartedAt[key] = now
                    }
                } else {
                    clearStartedAt.removeValue(forKey: key)
                }
            } else if isBreached {
                if let bStart = breachStartedAt[key] {
                    if now.timeIntervalSince(bStart) >= spec.sustainSeconds {
                        activeAnomalies[key] = ActiveAnomalyState(spec: spec, triggeredAt: now, currentValue: value)
                        clearStartedAt.removeValue(forKey: key)
                    }
                } else {
                    breachStartedAt[key] = now
                }
            } else {
                breachStartedAt.removeValue(forKey: key)
            }
        }
    }
}
