import Foundation

enum OperatingRegime: String, Codable, CaseIterable, Sendable {
    case coldStart = "Cold start"
    case idle = "Idle"
    case cityStopAndGo = "City stop-and-go"
    case highwayCruise = "Highway cruise"
}

enum ClimateZone: String, Codable, Sendable {
    case coldFreezing = "Sub-zero cold"
    case temperate = "Temperate"
    case aridHot = "Hot / arid"
}

enum BaselineAlertTier: String, Codable, Equatable, Sendable {
    case info = "Maintenance reminder"
    case attention = "Mechanical warning"
    case urgent = "Critical safety alert"
}

struct VehicleNominalProfile: Codable, Equatable, Sendable {
    let vehicleKey: String
    let displayName: String
    let isTurbocharged: Bool
    let nominalCoolantC: ClosedRange<Double>
    let criticalCoolantC: Double
    let nominalAlternatorV: ClosedRange<Double>
    let criticalOilTempC: Double

    static func resolve(vin: String?, vehicleName: String) -> VehicleNominalProfile {
        let key = UnifiedEnvelopeBuilder.hashedVehicleID(vin: vin)
        let upperVIN = vin?.uppercased() ?? ""
        let upperName = vehicleName.uppercased()
        let isHyundaiN = upperVIN.hasPrefix("KMHLN") || upperName.contains("ELANTRA N")
        let isTurbo = isHyundaiN || upperName.contains("TURBO") || upperName.contains("GTI") || upperName.contains("WRX")

        return VehicleNominalProfile(
            vehicleKey: key,
            displayName: isHyundaiN ? "Hyundai Elantra N (2.0T)" : vehicleName,
            isTurbocharged: isTurbo,
            nominalCoolantC: 82.0...98.0,
            criticalCoolantC: 108.0,
            nominalAlternatorV: 13.4...14.8,
            criticalOilTempC: isTurbo ? 128.0 : 122.0
        )
    }
}

struct RegimeSensorStats: Codable, Equatable, Sendable {
    var samples: [Double]
    var median: Double
    var p05: Double
    var p95: Double
    var mad: Double
    var emaMedian: Double
    var sampleCount: Int
}

struct TieredBaselineAlert: Identifiable, Equatable, Sendable {
    let id: String
    let sensorId: String
    let tier: BaselineAlertTier
    let title: String
    let message: String
    let recommendedAction: String
    let measuredValue: Double
    let regime: OperatingRegime
}

struct BaselineCalibrationSummary: Equatable, Sendable {
    var vehicleKey: String = ""
    var vehicleDescription: String = ""
    var currentRegime: OperatingRegime = .coldStart
    var climateZone: ClimateZone = .temperate
    var ambientTempC: Double?
    var totalSamplesCollected: Int = 0
    var calibratedRegimeCount: Int = 0
    var isCalibrated: Bool = false
    var isAdaptationFrozen: Bool = false
    var freezeReason: String?
    var regimeStats: [String: RegimeSensorStats] = [:] // key: "\(regime.rawValue)|\(sensorId)"
}

private struct PersistedBaselineState: Codable {
    var vehicleKey: String
    var totalSamples: Int
    var stats: [String: RegimeSensorStats]
}

/// Phase 4: 3-Stage Automated Environmental Baselining & Zero-Config Anomaly Detection Engine.
/// Stage 1: VIN & powertrain nominal fingerprinting.
/// Stage 2: Continuous ambient / IAT environmental normalization.
/// Stage 3: Rolling per-regime robust statistics (median, 5th/95th percentiles, MAD) with fault-freeze guard.
actor EnvironmentalBaseliner {
    static let trackedSensorIds: Set<String> = ["01:05", "01:42", "01:0F", "01:2F", "C:n_oil", "01:5C"]

    private let baseDirectory: URL
    private let maxWindowSize = 120
    private let calibrationThresholdPerRegime: Int

    private var nominalProfile: VehicleNominalProfile
    private var state: PersistedBaselineState
    private var sessionStartedAt: Date = Date()
    private var lastClimateZone: ClimateZone = .temperate
    private var lastAmbientC: Double?
    private var lastRegime: OperatingRegime = .coldStart
    private var isFrozen: Bool = false
    private var freezeReason: String?

    private var sustainStart: [String: Date] = [:]
    private var activeAlerts: [String: TieredBaselineAlert] = [:]

    init(
        baseDirectory: URL? = nil,
        calibrationThresholdPerRegime: Int = 15
    ) {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.baseDirectory = docs
        self.calibrationThresholdPerRegime = calibrationThresholdPerRegime
        let defaultProfile = VehicleNominalProfile.resolve(vin: nil, vehicleName: "Vehicle")
        self.nominalProfile = defaultProfile
        self.state = PersistedBaselineState(vehicleKey: defaultProfile.vehicleKey, totalSamples: 0, stats: [:])
    }

    func configure(vin: String?, vehicleName: String, now: Date = Date()) {
        self.sessionStartedAt = now
        self.nominalProfile = VehicleNominalProfile.resolve(vin: vin, vehicleName: vehicleName)
        self.sustainStart.removeAll()
        self.activeAlerts.removeAll()
        if let loaded = loadPersisted(vehicleKey: nominalProfile.vehicleKey) {
            self.state = loaded
        } else {
            self.state = PersistedBaselineState(vehicleKey: nominalProfile.vehicleKey, totalSamples: 0, stats: [:])
        }
    }

    func classifyRegime(
        rpm: Double?,
        speedKmh: Double?,
        coolantC: Double?,
        now: Date
    ) -> OperatingRegime {
        let elapsed = now.timeIntervalSince(sessionStartedAt)
        if let coolant = coolantC, coolant < 65.0 || elapsed < 120.0 {
            return .coldStart
        }
        let speed = speedKmh ?? 0.0
        if speed > 70.0 {
            return .highwayCruise
        }
        if speed <= 3.0 && (rpm ?? 800.0) <= 1150.0 {
            return .idle
        }
        return .cityStopAndGo
    }

    func classifyClimate(ambientC: Double?, intakeC: Double?) -> ClimateZone {
        let refTemp = ambientC ?? intakeC
        guard let t = refTemp else { return .temperate }
        if t <= 0.0 { return .coldFreezing }
        if t >= 35.0 { return .aridHot }
        return .temperate
    }

    /// Processes a batch of conditioned readings: updates climate/regime context, adapts baseline when fault-free,
    /// and emits tiered plain-language anomaly alerts.
    func process(
        readings: [DecodedReading],
        hasActiveDTCs: Bool,
        hasExternalAnomalies: Bool,
        now: Date = Date()
    ) -> (alerts: [TieredBaselineAlert], summary: BaselineCalibrationSummary) {
        let map = Dictionary(readings.map { ($0.sensorId, $0.value) }, uniquingKeysWith: { _, new in new })

        let rpm = map["01:0C"]
        let speed = map["01:0D"]
        let coolant = map["01:05"]
        let voltage = map["01:42"]
        let ambient = map["01:46"]
        let iat = map["01:0F"]
        let fuel = map["01:2F"]
        let oil = map["C:n_oil"] ?? map["01:5C"]

        if let ambient { lastAmbientC = ambient }
        lastClimateZone = classifyClimate(ambientC: lastAmbientC, intakeC: iat)
        lastRegime = classifyRegime(rpm: rpm, speedKmh: speed, coolantC: coolant, now: now)

        // Stage 2 & 3: Evaluate anomalies BEFORE updating adaptation so we freeze if a fault occurs
        evaluateAlerts(
            rpm: rpm,
            coolant: coolant,
            voltage: voltage,
            fuel: fuel,
            oil: oil,
            climate: lastClimateZone,
            regime: lastRegime,
            now: now
        )

        let faultActive = hasActiveDTCs || hasExternalAnomalies || !activeAlerts.isEmpty
        if faultActive {
            isFrozen = true
            if hasActiveDTCs {
                freezeReason = "Frozen because diagnostic trouble codes are present"
            } else {
                freezeReason = "Frozen while an active telemetry warning is present"
            }
        } else {
            isFrozen = false
            freezeReason = nil
            adaptBaseline(with: readings, regime: lastRegime)
        }

        return (Array(activeAlerts.values).sorted { $0.id < $1.id }, currentSummary())
    }

    func currentSummary() -> BaselineCalibrationSummary {
        let calibratedCount = OperatingRegime.allCases.filter { regime in
            let coolantKey = key(regime: regime, sensorId: "01:05")
            return (state.stats[coolantKey]?.sampleCount ?? 0) >= calibrationThresholdPerRegime
        }.count

        return BaselineCalibrationSummary(
            vehicleKey: nominalProfile.vehicleKey,
            vehicleDescription: nominalProfile.displayName,
            currentRegime: lastRegime,
            climateZone: lastClimateZone,
            ambientTempC: lastAmbientC,
            totalSamplesCollected: state.totalSamples,
            calibratedRegimeCount: calibratedCount,
            isCalibrated: calibratedCount >= 1 && state.totalSamples >= calibrationThresholdPerRegime,
            isAdaptationFrozen: isFrozen,
            freezeReason: freezeReason,
            regimeStats: state.stats
        )
    }

    func flushToDisk() {
        let url = fileURL(for: nominalProfile.vehicleKey)
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path
            )
        }
    }

    // MARK: - Rolling Robust Statistics

    private func adaptBaseline(with readings: [DecodedReading], regime: OperatingRegime) {
        var modified = false
        for r in readings where Self.trackedSensorIds.contains(r.sensorId) {
            let k = key(regime: regime, sensorId: r.sensorId)
            var entry = state.stats[k] ?? RegimeSensorStats(
                samples: [],
                median: r.value,
                p05: r.value,
                p95: r.value,
                mad: 0,
                emaMedian: r.value,
                sampleCount: 0
            )
            entry.samples.append(r.value)
            if entry.samples.count > maxWindowSize {
                entry.samples.removeFirst(entry.samples.count - maxWindowSize)
            }
            entry.sampleCount += 1
            let computed = Self.computeRobustStats(entry.samples, previousEMA: entry.emaMedian)
            entry.median = computed.median
            entry.p05 = computed.p05
            entry.p95 = computed.p95
            entry.mad = computed.mad
            entry.emaMedian = computed.ema
            state.stats[k] = entry
            state.totalSamples += 1
            modified = true
        }
        if modified && state.totalSamples % 25 == 0 {
            flushToDisk()
        }
    }

    static func computeRobustStats(
        _ values: [Double],
        previousEMA: Double? = nil,
        alpha: Double = 0.08
    ) -> (median: Double, p05: Double, p95: Double, mad: Double, ema: Double) {
        guard !values.isEmpty else { return (0, 0, 0, 0, 0) }
        let sorted = values.sorted()
        let med = percentile(sorted, p: 0.50)
        let p05 = percentile(sorted, p: 0.05)
        let p95 = percentile(sorted, p: 0.95)
        let absDevs = sorted.map { abs($0 - med) }.sorted()
        let mad = percentile(absDevs, p: 0.50)
        let ema = previousEMA.map { $0 * (1.0 - alpha) + med * alpha } ?? med
        return (med, p05, p95, mad, ema)
    }

    private static func percentile(_ sorted: [Double], p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let idx = max(0.0, min(Double(sorted.count - 1), p * Double(sorted.count - 1)))
        let lo = Int(floor(idx))
        let hi = Int(ceil(idx))
        if lo == hi { return sorted[lo] }
        let frac = idx - Double(lo)
        return sorted[lo] * (1.0 - frac) + sorted[hi] * frac
    }

    // MARK: - Stage 2 Normalized Alert Evaluation

    private func evaluateAlerts(
        rpm: Double?,
        coolant: Double?,
        voltage: Double?,
        fuel: Double?,
        oil: Double?,
        climate: ClimateZone,
        regime: OperatingRegime,
        now: Date
    ) {
        let hotClimateAllowance: Double = (climate == .aridHot) ? 4.0 : 0.0
        let coldVoltageAllowance: Double = (climate == .coldFreezing && regime == .coldStart) ? 0.3 : 0.0

        // Tier 1: Fuel level reminder
        if let fuel {
            if fuel <= 15.0 {
                activeAlerts["fuel_low"] = TieredBaselineAlert(
                    id: "fuel_low",
                    sensorId: "01:2F",
                    tier: .info,
                    title: "Low fuel",
                    message: String(format: "Fuel is at %.0f%% — plan a refueling stop soon.", fuel),
                    recommendedAction: "Refuel soon to protect the in-tank fuel pump.",
                    measuredValue: fuel,
                    regime: regime
                )
            } else if fuel >= 22.0 {
                activeAlerts.removeValue(forKey: "fuel_low")
            }
        }

        // Tier 2 & Tier 3: Coolant relative to calibrated regime baseline (plus climate normalization)
        if let coolant {
            let coolantStats = state.stats[key(regime: regime, sensorId: "01:05")]
            let upperBaseline: Double = {
                if let stats = coolantStats, stats.sampleCount >= calibrationThresholdPerRegime {
                    return max(nominalProfile.nominalCoolantC.upperBound, stats.p95 + hotClimateAllowance)
                }
                return nominalProfile.nominalCoolantC.upperBound + hotClimateAllowance
            }()

            let urgentThreshold = min(nominalProfile.criticalCoolantC + (hotClimateAllowance * 0.5), upperBaseline + 12.0)
            let attentionThreshold = upperBaseline + 6.0

            if coolant >= urgentThreshold {
                activeAlerts["coolant_temp"] = TieredBaselineAlert(
                    id: "coolant_temp",
                    sensorId: "01:05",
                    tier: .urgent,
                    title: "Engine overheating",
                    message: String(format: "Engine overheating at %.0f °C — pull over safely and turn off the engine.", coolant),
                    recommendedAction: "Stop driving as soon as safe and inspect coolant level once cool.",
                    measuredValue: coolant,
                    regime: regime
                )
            } else if coolant >= attentionThreshold {
                let start = sustainStart["coolant_att"] ?? now
                sustainStart["coolant_att"] = start
                if now.timeIntervalSince(start) >= 15.0 {
                    activeAlerts["coolant_temp"] = TieredBaselineAlert(
                        id: "coolant_temp",
                        sensorId: "01:05",
                        tier: .attention,
                        title: "Coolant warmer than baseline",
                        message: String(format: "Coolant temperature (%.0f °C) is elevated above your %@ baseline.", coolant, regime.rawValue.lowercased()),
                        recommendedAction: "Reduce heavy throttle load and monitor coolant temperature.",
                        measuredValue: coolant,
                        regime: regime
                    )
                }
            } else {
                sustainStart.removeValue(forKey: "coolant_att")
                if coolant <= upperBaseline + 2.0 {
                    activeAlerts.removeValue(forKey: "coolant_temp")
                }
            }
        }

        // Tier 2: Alternator voltage weak while engine is running
        if let voltage, let rpm, rpm > 400.0 {
            let triggerV = 13.2 - coldVoltageAllowance
            if voltage < triggerV {
                let start = sustainStart["volt_low"] ?? now
                sustainStart["volt_low"] = start
                if now.timeIntervalSince(start) >= 10.0 {
                    activeAlerts["volt_low"] = TieredBaselineAlert(
                        id: "volt_low",
                        sensorId: "01:42",
                        tier: .attention,
                        title: "Battery charging is weak",
                        message: String(format: "Charging voltage is %.1f V while running — have the alternator or battery checked.", voltage),
                        recommendedAction: "Inspect alternator belt tension and 12 V battery health.",
                        measuredValue: voltage,
                        regime: regime
                    )
                }
            } else {
                sustainStart.removeValue(forKey: "volt_low")
                if voltage >= 13.5 {
                    activeAlerts.removeValue(forKey: "volt_low")
                }
            }
        }

        // Tier 3: Critical engine oil temperature
        if let oil {
            let sid = state.stats[key(regime: regime, sensorId: "C:n_oil")] != nil ? "C:n_oil" : "01:5C"
            if oil >= nominalProfile.criticalOilTempC {
                activeAlerts["oil_temp"] = TieredBaselineAlert(
                    id: "oil_temp",
                    sensorId: sid,
                    tier: .urgent,
                    title: "Engine oil overheating",
                    message: String(format: "Engine oil temperature reached %.0f °C — take a cool-down lap or ease off load.", oil),
                    recommendedAction: "Reduce engine RPM and allow oil circulation to cool down.",
                    measuredValue: oil,
                    regime: regime
                )
            } else if oil <= nominalProfile.criticalOilTempC - 6.0 {
                activeAlerts.removeValue(forKey: "oil_temp")
            }
        }
    }

    private func key(regime: OperatingRegime, sensorId: String) -> String {
        "\(regime.rawValue)|\(sensorId)"
    }

    private func fileURL(for vehicleKey: String) -> URL {
        baseDirectory.appendingPathComponent("baseline_\(vehicleKey).json")
    }

    private func loadPersisted(vehicleKey: String) -> PersistedBaselineState? {
        let url = fileURL(for: vehicleKey)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PersistedBaselineState.self, from: data)
    }
}
