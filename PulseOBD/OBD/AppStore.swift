import Foundation
import SwiftUI
import UIKit
import Combine
import AudioToolbox

@MainActor
final class AppStore: ObservableObject {
    @Published var config: AppConfig {
        didSet { saveConfig() }
    }
    @Published var activePageIndex: Int = 0
    @Published var isCustomisingDashboard: Bool = false
    @Published var isShowingConnectionSheet: Bool = false

    @Published private(set) var values: [String: Double] = [:]
    @Published private(set) var peaks: [String: Double] = [:]
    @Published private(set) var history: [String: [Double]] = [:]
    @Published private(set) var supportedStandardPIDs: Set<String> = []
    @Published private(set) var activeAlertMessages: [String: String] = [:]
    @Published private(set) var trips: [TripRecord] = []
    @Published private(set) var dtcs: [DiagnosticTroubleCode] = []
    @Published private(set) var isScanningDTCs: Bool = false
    @Published private(set) var pollingHz: Double = 0

    @Published var carStatus: CarStatus = CarStatus()

    let ble = BLEOBDManager()

    private var pollingTask: Task<Void, Never>?
    private var bleCancellable: AnyCancellable?
    private var lastAlertTrigger: [String: Date] = [:]
    private var baroLastFetched: Date = .distantPast
    private var simPhase: Double = 0
    private var activeTripStart: Date?
    private var tripDistanceKm: Double = 0
    private var tripMaxRpm: Double = 0
    private var tripMaxSpeed: Double = 0
    private var tripMaxBoost: Double = -100
    private var tripMaxOil: Double?
    private var lastPollTimestamp: Date?

    private let configKey = "pulseobd.appconfig.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: configKey),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = AppConfig()
        }
        loadTrips()
        bleCancellable = ble.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var allSensors: [OBDSensor] {
        SensorCatalog.standardSensors + config.customPids
    }

    func sensor(for id: String) -> OBDSensor? {
        allSensors.first { $0.id == id }
    }

    var currentPage: DashboardPage? {
        guard !config.pages.isEmpty else { return nil }
        let idx = min(max(0, activePageIndex), config.pages.count - 1)
        return config.pages[idx]
    }

    var currentRPM: Double {
        values["01:0C"] ?? 0
    }

    var shiftBarProgress: Double {
        let shift = max(3000, config.theme.shiftRpm)
        let start = shift * 0.55
        return min(1, max(0, (currentRPM - start) / (shift - start)))
    }

    var isAtShiftPoint: Bool {
        currentRPM >= config.theme.shiftRpm && config.theme.shiftFlash
    }

    // MARK: - Connection & Polling Lifecycle

    func startDemo() {
        ble.startDemoMode()
        startTripIfNeeded()
        startPollingLoop()
    }

    func connect(to adapter: DiscoveredBLEAdapter) async {
        do {
            try await ble.connect(to: adapter, adaptiveTiming: config.adaptiveTiming)
            config.lastAdapterName = adapter.name
            config.lastAdapterUUID = adapter.id.uuidString
            await probeSupportedStandardPIDs()
            startTripIfNeeded()
            startPollingLoop()
        } catch {
            ble.log("Connection failed: \(error.localizedDescription)")
        }
    }

    func disconnect() {
        pollingTask?.cancel()
        pollingTask = nil
        finalizeActiveTrip()
        ble.disconnect()
        pollingHz = 0
    }

    func resetPeaks() {
        peaks.removeAll()
    }

    func restoreDefaultPages() {
        config.pages = AppConfig.defaultPages
        activePageIndex = 0
    }

    func restoreElantraNPackDefaults() {
        let userOnly = config.customPids.filter { !$0.isElantraNPack }
        config.customPids = SensorCatalog.elantraNPack + userOnly
    }

    func restoreAllDefaults() {
        config = AppConfig()
        activePageIndex = 0
    }

    func exportBackupJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    func importBackupJSON(_ json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return false
        }
        config = decoded
        activePageIndex = 0
        return true
    }

    // MARK: - Polling Engine

    private func startPollingLoop() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let tickStart = Date()
                if case .demo = self.ble.connectionState {
                    self.stepDemoSimulation()
                    self.updatePollingMetrics(tickStart: tickStart)
                    try? await Task.sleep(nanoseconds: 66_000_000) // ~15 Hz smooth demo
                } else if case .connected = self.ble.connectionState {
                    await self.pollLiveCycle()
                    self.updatePollingMetrics(tickStart: tickStart)
                    try? await Task.sleep(nanoseconds: 20_000_000)
                } else {
                    break
                }
            }
        }
    }

    private func updatePollingMetrics(tickStart: Date) {
        let dt = Date().timeIntervalSince(tickStart)
        if dt > 0 {
            let instantHz = 1.0 / dt
            pollingHz = pollingHz == 0 ? min(30, instantHz) : (pollingHz * 0.8 + min(30, instantHz) * 0.2)
        }
        updateTripMetrics()
        evaluateAlerts()
    }

    private func probeSupportedStandardPIDs() async {
        var supported: Set<String> = []
        for baseCmd in ["0100", "0120", "0140", "0160"] {
            guard let reply = try? await ble.sendCommand(baseCmd),
                  let bytes = BLEOBDManager.parseSingleCommandBytes(rawReply: reply, command: baseCmd),
                  bytes.count >= 4,
                  let baseOffset = UInt8(baseCmd.dropFirst(2), radix: 16) else {
                continue
            }
            for byteIdx in 0..<4 {
                let b = bytes[byteIdx]
                for bit in 0..<8 {
                    if ((b >> (7 - bit)) & 1) == 1 {
                        let pidNum = Int(baseOffset) + byteIdx * 8 + bit + 1
                        supported.insert(String(format: "01:%02X", pidNum))
                    }
                }
            }
            if (bytes[3] & 0x01) == 0 { break }
        }
        supportedStandardPIDs = supported
        ble.log("\(supported.count) standard PIDs reported by the car")
    }

    private func pollLiveCycle() async {
        var neededIds = Set(currentPage?.widgets.map(\.sensorId) ?? [])
        for alert in config.alerts where alert.enabled {
            neededIds.insert(alert.sensorId)
        }
        neededIds.insert("01:0C") // RPM for shift light
        neededIds.insert("01:0D") // Speed for trip distance

        if neededIds.contains("derived:boost") {
            neededIds.insert("01:0B")
            if Date().timeIntervalSince(baroLastFetched) > 30 || values["01:33"] == nil {
                neededIds.insert("01:33")
            }
        }

        let sensorsToPoll = neededIds.compactMap { sensor(for: $0) }
        let stdSensors = sensorsToPoll.filter { $0.isStandardMode01 }
        let customSensors = sensorsToPoll.filter { !$0.isStandardMode01 && !$0.command.isEmpty }

        // 1. Standard Mode 01 PIDs (batched up to 6 per CAN request unless singlePidAdapters is enabled)
        if !stdSensors.isEmpty {
            try? await ble.setHeader("7DF")
            if config.singlePidAdapters {
                for s in stdSensors {
                    await pollSingleSensor(s)
                }
            } else {
                let pids = stdSensors.compactMap(\.mode01PidByte)
                for chunkStart in stride(from: 0, to: pids.count, by: 6) {
                    let chunk = Array(pids[chunkStart..<min(chunkStart + 6, pids.count)])
                    let cmd = "01" + chunk.map { String(format: "%02X", $0) }.joined()
                    if chunk.count == 1, let s = stdSensors.first(where: { $0.mode01PidByte == chunk[0] }) {
                        await pollSingleSensor(s)
                    } else if let reply = try? await ble.sendCommand(cmd, timeoutSeconds: 1.5) {
                        let parsed = BLEOBDManager.parseBatchedMode01Reply(rawReply: reply, requestedPIDs: chunk)
                        if parsed.isEmpty {
                            ble.log("Combined reply didn't decode cleanly; switching to single requests")
                            config.singlePidAdapters = true
                            for pid in chunk {
                                if let s = stdSensors.first(where: { $0.mode01PidByte == pid }) {
                                    await pollSingleSensor(s)
                                }
                            }
                        } else {
                            for (pid, bytes) in parsed {
                                if let s = stdSensors.first(where: { $0.mode01PidByte == pid }),
                                   let val = try? FormulaEvaluator.evaluate(s.formula, bytes: bytes) {
                                    recordReading(sensorId: s.id, value: val)
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2. Mode 22 / Custom PIDs grouped by (header, command) so shared frames like 22E001 / 2201A4 run once
        struct QueryKey: Hashable { let header: String; let command: String }
        let grouped = Dictionary(grouping: customSensors) {
            QueryKey(header: $0.header.uppercased(), command: $0.command.uppercased())
        }
        for (key, groupSensors) in grouped {
            try? await ble.setHeader(key.header.isEmpty ? "7DF" : key.header)
            if let reply = try? await ble.sendCommand(key.command, timeoutSeconds: 1.8),
               let bytes = BLEOBDManager.parseSingleCommandBytes(rawReply: reply, command: key.command) {
                for s in groupSensors {
                    if let val = try? FormulaEvaluator.evaluate(s.formula, bytes: bytes) {
                        recordReading(sensorId: s.id, value: val)
                    }
                }
            }
        }

        // Derived boost = MAP - Baro
        if let map = values["01:0B"] {
            let baro = values["01:33"] ?? 101.3
            recordReading(sensorId: "derived:boost", value: map - baro)
        }
        if values["01:33"] != nil {
            baroLastFetched = Date()
        }
    }

    private func pollSingleSensor(_ s: OBDSensor) async {
        guard !s.command.isEmpty,
              let reply = try? await ble.sendCommand(s.command, timeoutSeconds: 1.5),
              let bytes = BLEOBDManager.parseSingleCommandBytes(rawReply: reply, command: s.command),
              let val = try? FormulaEvaluator.evaluate(s.formula, bytes: bytes) else {
            return
        }
        recordReading(sensorId: s.id, value: val)
    }

    func testCustomPid(_ pid: OBDSensor) async -> String {
        if case .demo = ble.connectionState {
            let demoBytes: [UInt8] = Array(repeating: 0x64, count: 60)
            do {
                let val = try FormulaEvaluator.evaluate(pid.formula, bytes: demoBytes)
                return "Demo formula ok: \(String(format: "%.\(pid.decimals)f", val)) \(pid.unit)"
            } catch {
                return "Formula error: \(error.localizedDescription)"
            }
        }
        guard case .connected = ble.connectionState else {
            return "Connect to an OBD adapter (or Demo mode) to test live"
        }
        do {
            try await ble.setHeader(pid.header.isEmpty ? "7DF" : pid.header)
            let reply = try await ble.sendCommand(pid.command, timeoutSeconds: 2.2)
            guard let bytes = BLEOBDManager.parseSingleCommandBytes(rawReply: reply, command: pid.command) else {
                return "Car didn't answer \(pid.command) at \(pid.header): \(reply.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
            let val = try FormulaEvaluator.evaluate(pid.formula, bytes: bytes)
            let hexPreview = bytes.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ")
            return "Reply [\(hexPreview)\(bytes.count > 12 ? "…" : "")] → \(String(format: "%.\(pid.decimals)f", val)) \(pid.unit)"
        } catch {
            return "Test failed: \(error.localizedDescription)"
        }
    }

    // MARK: - DTC Scanning & Clearing

    func scanDTCs() async {
        isScanningDTCs = true
        defer { isScanningDTCs = false }

        if case .demo = ble.connectionState {
            try? await Task.sleep(nanoseconds: 350_000_000)
            dtcs = []
            return
        }
        guard case .connected = ble.connectionState else { return }

        try? await ble.setHeader("7DF")
        var found: [DiagnosticTroubleCode] = []
        if let confirmedReply = try? await ble.sendCommand("03", timeoutSeconds: 2.5) {
            found.append(contentsOf: BLEOBDManager.parseDTCs(rawReply: confirmedReply, isPending: false))
        }
        if let pendingReply = try? await ble.sendCommand("07", timeoutSeconds: 2.5) {
            found.append(contentsOf: BLEOBDManager.parseDTCs(rawReply: pendingReply, isPending: true))
        }
        dtcs = found
    }

    func clearDTCs() async {
        if case .demo = ble.connectionState {
            dtcs = []
            return
        }
        guard case .connected = ble.connectionState else { return }
        try? await ble.setHeader("7DF")
        _ = try? await ble.sendCommand("04", timeoutSeconds: 2.5)
        await scanDTCs()
    }

    // MARK: - Demo Simulation

    private func stepDemoSimulation() {
        simPhase += 0.06
        let pull = max(0, sin(simPhase * 0.45)) // throttle pull cycle
        let rpm = 850 + pull * 5950 + sin(simPhase * 3.1) * 140
        let gear = min(8.0, max(1.0, floor(1 + pull * 6.5)))
        let speed = min(215, max(0, pull * 138 + sin(simPhase * 0.3) * 12))
        let throttle = min(100, max(4, pull * 96))
        let boost = -45 + pull * 195 + sin(simPhase * 2.2) * 6
        let oil = 92.0 + pull * 9.0 + sin(simPhase * 0.08) * 1.5
        let coolant = 90.0 + pull * 4.0
        let dct1 = 78.0 + pull * 16.0
        let dct2 = 76.0 + pull * 14.0
        let iat = 32.0 + pull * 11.0
        let wgp = min(100, max(12, 88 - pull * 58))
        let kr = pull > 0.85 ? -1.1 : 0.0
        let lambdaVal = pull > 0.6 ? 0.81 : 1.00

        recordReading(sensorId: "01:0C", value: rpm)
        recordReading(sensorId: "01:0D", value: speed)
        recordReading(sensorId: "01:05", value: coolant)
        recordReading(sensorId: "01:0B", value: 101.3 + boost)
        recordReading(sensorId: "01:33", value: 101.3)
        recordReading(sensorId: "derived:boost", value: boost)
        recordReading(sensorId: "01:11", value: throttle)
        recordReading(sensorId: "01:49", value: throttle)
        recordReading(sensorId: "01:04", value: min(100, 18 + pull * 78))
        recordReading(sensorId: "01:0F", value: iat)
        recordReading(sensorId: "01:0E", value: 18 - pull * 10)
        recordReading(sensorId: "01:10", value: 4.5 + pull * 185)
        recordReading(sensorId: "01:06", value: sin(simPhase) * 2.4)
        recordReading(sensorId: "01:07", value: -0.8)
        recordReading(sensorId: "01:23", value: 5500 + pull * 14500)
        recordReading(sensorId: "01:34", value: lambdaVal)
        recordReading(sensorId: "01:44", value: lambdaVal)
        recordReading(sensorId: "01:2F", value: 68.0)
        recordReading(sensorId: "01:42", value: 14.3)
        recordReading(sensorId: "01:61", value: pull * 95)
        recordReading(sensorId: "01:62", value: pull * 93)
        recordReading(sensorId: "01:63", value: 392)
        recordReading(sensorId: "01:5E", value: 1.2 + pull * 34)

        recordReading(sensorId: "C:n_oil", value: oil)
        recordReading(sensorId: "C:n_tp", value: boost)
        recordReading(sensorId: "C:n_wgp", value: wgp)
        recordReading(sensorId: "C:n_kr", value: kr)
        recordReading(sensorId: "C:n_iat", value: iat)
        recordReading(sensorId: "C:n_dct1", value: dct1)
        recordReading(sensorId: "C:n_dct2", value: dct2)
        recordReading(sensorId: "C:n_gear", value: gear)

        carStatus.parked = speed < 1.5
        carStatus.handbrake = speed < 1.5
        carStatus.brake = pull < 0.12 && speed > 5
    }

    private func recordReading(sensorId: String, value: Double) {
        guard value.isFinite else { return }
        values[sensorId] = value
        if let prev = peaks[sensorId] {
            if value > prev { peaks[sensorId] = value }
        } else {
            peaks[sensorId] = value
        }
        var arr = history[sensorId, default: []]
        arr.append(value)
        if arr.count > 90 {
            arr.removeFirst(arr.count - 90)
        }
        history[sensorId] = arr
    }

    // MARK: - Alerts & Trips

    private func evaluateAlerts() {
        var nextActive: [String: String] = [:]
        for rule in config.alerts where rule.enabled {
            guard let val = values[rule.sensorId], let s = sensor(for: rule.sensorId) else { continue }
            var breached: String?
            if let hi = rule.limitHigh, val >= hi {
                breached = "\(s.shortLabel) high: \(s.formatValue(val, unitSystem: config.unitSystem)) \(s.displayUnit(config.unitSystem))"
            } else if let lo = rule.limitLow, val <= lo {
                breached = "\(s.shortLabel) low: \(s.formatValue(val, unitSystem: config.unitSystem)) \(s.displayUnit(config.unitSystem))"
            }
            if let msg = breached {
                nextActive[rule.id] = msg
                let last = lastAlertTrigger[rule.id] ?? .distantPast
                if Date().timeIntervalSince(last) > 8 {
                    lastAlertTrigger[rule.id] = Date()
                    if rule.vibrate {
                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    }
                    if rule.sound {
                        AudioServicesPlaySystemSound(1057)
                    }
                }
            }
        }
        activeAlertMessages = nextActive
    }

    private func startTripIfNeeded() {
        guard activeTripStart == nil else { return }
        activeTripStart = Date()
        tripDistanceKm = 0
        tripMaxRpm = 0
        tripMaxSpeed = 0
        tripMaxBoost = -100
        tripMaxOil = nil
        lastPollTimestamp = Date()
    }

    private func updateTripMetrics() {
        guard activeTripStart != nil else { return }
        let now = Date()
        let dtHours = (lastPollTimestamp.map { now.timeIntervalSince($0) } ?? 0) / 3600.0
        lastPollTimestamp = now

        if let speed = values["01:0D"], speed > 0 {
            tripDistanceKm += speed * max(0, min(0.01, dtHours))
            tripMaxSpeed = max(tripMaxSpeed, speed)
        }
        if let rpm = values["01:0C"] {
            tripMaxRpm = max(tripMaxRpm, rpm)
        }
        if let boost = values["derived:boost"] ?? values["C:n_tp"] {
            tripMaxBoost = max(tripMaxBoost, boost)
        }
        if let oil = values["C:n_oil"] ?? values["01:5C"] {
            tripMaxOil = max(tripMaxOil ?? oil, oil)
        }
    }

    private func finalizeActiveTrip() {
        guard let start = activeTripStart else { return }
        let duration = Date().timeIntervalSince(start)
        activeTripStart = nil
        guard duration >= 10 || tripDistanceKm >= 0.05 else { return }

        let record = TripRecord(
            startedAt: start,
            endedAt: Date(),
            durationSec: duration,
            distanceKm: tripDistanceKm,
            maxRpm: tripMaxRpm,
            maxSpeedKmh: tripMaxSpeed,
            maxBoostKpa: tripMaxBoost,
            maxOilTempC: tripMaxOil,
            pinned: false
        )
        trips.insert(record, at: 0)
        if trips.count > 40 {
            let pinned = trips.filter(\.pinned)
            let unpinned = trips.filter { !$0.pinned }.prefix(max(0, 40 - pinned.count))
            trips = (pinned + unpinned).sorted { $0.startedAt > $1.startedAt }
        }
        saveTrips()
    }

    func togglePinTrip(_ trip: TripRecord) {
        guard let idx = trips.firstIndex(where: { $0.id == trip.id }) else { return }
        let currentlyPinned = trips.filter(\.pinned).count
        if !trips[idx].pinned && currentlyPinned >= 10 { return }
        trips[idx].pinned.toggle()
        saveTrips()
    }

    func deleteTrip(_ trip: TripRecord) {
        trips.removeAll { $0.id == trip.id }
        saveTrips()
    }

    // MARK: - Persistence

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configKey)
        }
    }

    private var tripsFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("trips.json")
    }

    private func loadTrips() {
        guard let data = try? Data(contentsOf: tripsFileURL),
              let decoded = try? JSONDecoder().decode([TripRecord].self, from: data) else {
            return
        }
        trips = decoded
    }

    private func saveTrips() {
        if let data = try? JSONEncoder().encode(trips) {
            try? data.write(to: tripsFileURL, options: .atomic)
        }
    }
}
