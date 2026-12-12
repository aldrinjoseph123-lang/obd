import Foundation
import SwiftUI
import UIKit
import AudioToolbox
import BackgroundTasks

/// Coordinates transport lifecycle, ELM327 polling, continuous trip recording, replay, alerts, and configuration.
@MainActor
final class SessionManager: ObservableObject {
    @Published var config: AppConfig {
        didSet { saveConfig() }
    }
    @Published var activePageIndex: Int = 0
    @Published var isCustomisingDashboard: Bool = false
    @Published var isShowingConnectionSheet: Bool = false
    @Published var extraMonitoredSensorIds: Set<String> = []

    @Published private(set) var lifecycleState: SessionLifecycleState = .idle
    @Published private(set) var handshakePhase: HandshakePhase = .unconfigured
    @Published private(set) var capabilityMatrix: CapabilityMatrix?
    @Published private(set) var supportedStandardPIDs: Set<String> = []
    @Published private(set) var activeAlertMessages: [String: String] = [:]
    @Published private(set) var activeAnomalies: [ActiveAnomalyState] = []
    @Published private(set) var latestDeltaTick: DeltaTelemetryTick?
    @Published private(set) var dtcs: [DiagnosticTroubleCode] = []
    @Published private(set) var isScanningDTCs: Bool = false
    @Published private(set) var recoveredAlertBanner: String?
    @Published private(set) var lastIgnitionNote: String?
    @Published private(set) var pendingSyncCount: Int = 0
    @Published private(set) var syncStorageBytes: Int64 = 0
    @Published private(set) var baselineAlerts: [TieredBaselineAlert] = []
    @Published private(set) var baselineSummary: BaselineCalibrationSummary = BaselineCalibrationSummary()

    let bleManager: LiveBLEManager
    let telemetryEngine: TelemetryEngine
    let telemetryPublisher: TelemetryPublisher
    let tripRepository: TripRepository
    let replayController: ReplayController
    let metricKitObserver: MetricKitObserver
    let syncQueue: SyncQueueRepository
    let notificationManager: SafetyNotificationManager

    private let scheduler = TieredScheduler()
    private let conditioner = SignalConditioner()
    private let ignitionMonitor = IgnitionMonitor()
    private let baseliner = EnvironmentalBaseliner()
    private var elmClient: ELM327Client?
    private var activeRecorder: TripRecorder?
    private var pollingTask: Task<Void, Never>?
    private var baroLastFetched: Date = .distantPast
    private var lastAlertTrigger: [String: Date] = [:]
    private var sessionDeltaEvents: [EnvelopeEvent] = []
    private var previousAnomalyIds: Set<String> = []
    private var envelopeSeq: Int = 0
    private var sessionStartedAt: Date = Date()
    private let configKey = "pulseobd.appconfig.v2"

    init(
        bleManager: LiveBLEManager,
        telemetryEngine: TelemetryEngine,
        telemetryPublisher: TelemetryPublisher,
        tripRepository: TripRepository,
        replayController: ReplayController,
        metricKitObserver: MetricKitObserver,
        syncQueue: SyncQueueRepository? = nil,
        notificationManager: SafetyNotificationManager? = nil
    ) {
        self.bleManager = bleManager
        self.telemetryEngine = telemetryEngine
        self.telemetryPublisher = telemetryPublisher
        self.tripRepository = tripRepository
        self.replayController = replayController
        self.metricKitObserver = metricKitObserver
        self.syncQueue = syncQueue ?? SyncQueueRepository()
        self.notificationManager = notificationManager ?? SafetyNotificationManager()

        if let data = UserDefaults.standard.data(forKey: configKey),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = AppConfig()
        }

        bleManager.setAttemptLogger { [weak self] level, msg in
            Task { @MainActor in
                self?.tripRepository.appendConnectionAttemptLog(level: level, message: msg)
            }
        }
    }

    func performStartupRecovery() async {
        await tripRepository.recoverAndReload()
        if !tripRepository.recoveredTripIds.isEmpty {
            recoveredAlertBanner = "Recovered \(tripRepository.recoveredTripIds.count) interrupted trip(s) from storage."
        }
        await baseliner.configure(vin: capabilityMatrix?.vehicle.vin, vehicleName: config.vehicleProfile.name)
        baselineSummary = await baseliner.currentSummary()
        await notificationManager.refreshAuthorizationStatus()
        await refreshSyncStats()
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

    var shiftBarProgress: Double {
        let rpm = telemetryPublisher.snapshot.values["01:0C"] ?? 0
        let shift = max(3000, config.theme.shiftRpm)
        let start = shift * 0.55
        return min(1, max(0, (rpm - start) / (shift - start)))
    }

    var isAtShiftPoint: Bool {
        let rpm = telemetryPublisher.snapshot.values["01:0C"] ?? 0
        return rpm >= config.theme.shiftRpm && config.theme.shiftFlash
    }

    // MARK: - Connection & Recording Lifecycle

    func startScan() {
        tripRepository.beginConnectionAttempt(adapterName: "BLE Scanner")
        do {
            try bleManager.startScan()
            lifecycleState = .scanning
        } catch {
            lifecycleState = .error(error.localizedDescription)
            tripRepository.finishConnectionAttempt(outcome: "Failed: \(error.localizedDescription)")
        }
    }

    func stopScan() {
        bleManager.stopScan()
        if case .scanning = lifecycleState {
            lifecycleState = .idle
        }
    }

    func connectBLE(to adapter: DiscoveredAdapter) async {
        await disconnect()
        tripRepository.beginConnectionAttempt(adapterName: adapter.name)
        lifecycleState = .connecting(adapter.name)

        do {
            let transport = try await bleManager.connect(to: adapter)
            config.lastAdapterName = adapter.name
            config.lastAdapterUUID = adapter.id.uuidString
            try await startSession(with: transport, adapterName: adapter.name)
            tripRepository.finishConnectionAttempt(outcome: "Connected & Recording")
        } catch {
            lifecycleState = .error(error.localizedDescription)
            tripRepository.appendConnectionAttemptLog(level: "error", message: error.localizedDescription)
            tripRepository.finishConnectionAttempt(outcome: "Failed: \(error.localizedDescription)")
        }
    }

    func startSimulator() async {
        await disconnect()
        let sim = SimulatorTransport()
        let name = await sim.adapterName
        tripRepository.beginConnectionAttempt(adapterName: name)
        do {
            try await startSession(with: sim, adapterName: name)
            tripRepository.finishConnectionAttempt(outcome: "Simulator Recording")
        } catch {
            lifecycleState = .error(error.localizedDescription)
            tripRepository.finishConnectionAttempt(outcome: "Failed: \(error.localizedDescription)")
        }
    }

    private func startSession(with transport: any OBDTransport, adapterName: String) async throws {
        replayController.stop()
        await telemetryEngine.reset()
        await scheduler.reset()
        await conditioner.reset()
        await ignitionMonitor.reset()
        sessionDeltaEvents.removeAll()
        previousAnomalyIds.removeAll()
        envelopeSeq = 0
        sessionStartedAt = Date()
        lastIgnitionNote = nil
        activeAnomalies = []
        notificationManager.syncAnomalies([])
        telemetryPublisher.enableVSyncInterpolation = config.theme.smoothGauges
        telemetryPublisher.startCoalescing()

        let recorder = try tripRepository.createTripRecorder(
            adapterName: adapterName,
            transportKind: transport.kind,
            vehicleName: config.vehicleProfile.name
        )
        self.activeRecorder = recorder

        let client = ELM327Client(transport: transport, observer: recorder)
        self.elmClient = client
        await client.setOnUnexpectedDisconnect { [weak self] in
            Task { @MainActor in
                await self?.handleUnexpectedDisconnect()
            }
        }

        lifecycleState = .connecting(adapterName)
        handshakePhase = .probingDongle
        let matrix = try await ValidationHandshake.run(
            client: client,
            adapterName: adapterName,
            transportKind: transport.kind,
            candidateExtendedSensors: config.customPids
        ) { [weak self] phase in
            await MainActor.run {
                self?.handshakePhase = phase
            }
        }
        self.capabilityMatrix = matrix
        self.supportedStandardPIDs = matrix.activeStandardPIDs
        await baseliner.configure(vin: matrix.vehicle.vin, vehicleName: config.vehicleProfile.name)
        baselineSummary = await baseliner.currentSummary()
        baselineAlerts = []
        if matrix.recommendedBatchSize == 1 {
            config.singlePidAdapters = true
        }
        await recorder.updateAdapterMetadata(
            firmware: matrix.adapter.firmwareIdentifier,
            protocolName: matrix.vehicle.protocolDescription,
            supportedPIDs: Array(matrix.activeStandardPIDs)
        )

        lifecycleState = .recording(adapter: adapterName, kind: transport.kind)
        startPollingLoop(client: client, recorder: recorder, kind: transport.kind)
    }

    func disconnect() async {
        await finalizeActiveSession(status: .completed, nextState: .idle)
    }

    private func handleUnexpectedDisconnect() async {
        guard lifecycleState.isLiveOrSimulated else { return }
        tripRepository.appendConnectionAttemptLog(level: "warning", message: "Adapter transport disconnected unexpectedly")
        await finalizeActiveSession(status: .interrupted, nextState: .interrupted("Adapter disconnected"))
    }

    private func finalizeActiveSession(status: TripLifecycleStatus, nextState: SessionLifecycleState) async {
        pollingTask?.cancel()
        pollingTask = nil
        telemetryPublisher.stopCoalescing()

        if let client = elmClient {
            await client.stop()
            elmClient = nil
        }
        if let recorder = activeRecorder {
            await baseliner.flushToDisk()
            let (finalizedManifest, _) = await recorder.finalize(status: status)
            activeRecorder = nil
            await tripRepository.recoverAndReload()
            tripRepository.enforceRetention(maxTrips: config.maxStoredTrips)
            await enqueueSyncEnvelope(for: finalizedManifest)
        }
        if !lifecycleState.isReplaying {
            lifecycleState = nextState
            handshakePhase = .unconfigured
        }
    }

    func startOfflineReplay(for manifest: TripManifest) async {
        await disconnect()
        let details = await tripRepository.loadDiagnosticDetails(for: manifest.tripId)
        telemetryPublisher.startCoalescing()
        await replayController.loadTrip(manifest: manifest, exchanges: details.exchanges, sensors: allSensors)
        lifecycleState = .replaying(tripId: manifest.tripId)
    }

    func exitReplay() async {
        replayController.stop()
        telemetryPublisher.stopCoalescing()
        await telemetryEngine.reset()
        await telemetryPublisher.refreshImmediately()
        lifecycleState = .idle
    }

    // MARK: - Polling Pipeline (Independent of Visible Screen)

    private func startPollingLoop(client: ELM327Client, recorder: TripRecorder, kind: TransportKind) {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.pollCycle(client: client, recorder: recorder)
                let pauseNs: UInt64 = kind == .simulator ? 65_000_000 : 18_000_000
                try? await Task.sleep(nanoseconds: pauseNs)
            }
        }
    }

    func setBackgroundMode(_ isBackground: Bool) {
        Task {
            await scheduler.setBackground(isBackground)
        }
    }

    private func pollCycle(client: ELM327Client, recorder: TripRecorder) async {
        var neededIds = Set(currentPage?.widgets.map(\.sensorId) ?? [])
        neededIds.formUnion(config.activeLiveGraphSeriesIds)
        neededIds.formUnion(extraMonitoredSensorIds)
        for alert in config.alerts where alert.enabled {
            neededIds.insert(alert.sensorId)
        }
        // Always track Tier 0-2 core safety and health signals
        neededIds.formUnion(["01:0C", "01:0D", "01:05", "01:11", "01:0B", "01:2F", "01:42", "01:46"])

        if Date().timeIntervalSince(baroLastFetched) > 30 || telemetryPublisher.snapshot.values["01:33"] == nil {
            neededIds.insert("01:33")
        }

        let candidateSensors = neededIds.compactMap { sensor(for: $0) }
        let dueSensors = await scheduler.dueSensors(from: candidateSensors, now: Date(), maxPerCycle: 10)
        guard !dueSensors.isEmpty else { return }

        let stdSensors = dueSensors.filter { $0.isStandardMode01 }
        let allowExtended = capabilityMatrix?.extendedTelemetryEnabled ?? true
        let customSensors = allowExtended
            ? dueSensors.filter { !$0.isStandardMode01 && !$0.command.isEmpty }
            : []
        var batchReadings: [DecodedReading] = []

        if !stdSensors.isEmpty {
            try? await client.setHeader("7DF")
            if config.singlePidAdapters {
                for s in stdSensors {
                    if let r = await pollSingle(s, client: client, recorder: recorder) {
                        batchReadings.append(r)
                    }
                }
            } else {
                let pids = stdSensors.compactMap(\.mode01PidByte)
                for chunkStart in stride(from: 0, to: pids.count, by: 6) {
                    let chunk = Array(pids[chunkStart..<min(chunkStart + 6, pids.count)])
                    let cmd = "01" + chunk.map { String(format: "%02X", $0) }.joined()
                    if chunk.count == 1, let s = stdSensors.first(where: { $0.mode01PidByte == chunk[0] }) {
                        if let r = await pollSingle(s, client: client, recorder: recorder) {
                            batchReadings.append(r)
                        }
                    } else if let reply = try? await client.sendCommand(cmd, timeoutSeconds: 1.5) {
                        let chunkSensors = stdSensors.filter { s in
                            guard let b = s.mode01PidByte else { return false }
                            return chunk.contains(b)
                        }
                        let decoded = PIDDecoder.decodeBatchedMode01(rawReply: reply, sensors: chunkSensors)
                        if decoded.readings.isEmpty {
                            config.singlePidAdapters = true
                            await recorder.recordDiagnosticEvent(
                                DiagnosticEventRecord(
                                    category: .parser,
                                    severity: .warning,
                                    command: cmd,
                                    rawReply: reply,
                                    message: "Combined Mode 01 reply failed; switched to single-PID requests"
                                )
                            )
                            for s in chunkSensors {
                                if let r = await pollSingle(s, client: client, recorder: recorder) {
                                    batchReadings.append(r)
                                }
                            }
                        } else {
                            batchReadings.append(contentsOf: decoded.readings)
                            for err in decoded.errors {
                                await recorder.didEncounterError(err, command: cmd)
                            }
                        }
                    }
                }
            }
        }

        struct QueryKey: Hashable { let header: String; let command: String }
        let grouped = Dictionary(grouping: customSensors) {
            QueryKey(header: $0.header.uppercased(), command: $0.command.uppercased())
        }
        for (key, groupSensors) in grouped {
            try? await client.setHeader(key.header.isEmpty ? "7DF" : key.header)
            if let reply = try? await client.sendCommand(key.command, timeoutSeconds: 1.8) {
                let decoded = PIDDecoder.decodeSharedMode22(rawReply: reply, command: key.command, sensors: groupSensors)
                batchReadings.append(contentsOf: decoded.readings)
                for err in decoded.errors {
                    await recorder.didEncounterError(err, command: key.command)
                }
            }
        }

        if batchReadings.contains(where: { $0.sensorId == "01:33" }) {
            baroLastFetched = Date()
        }

        let result = await conditioner.ingest(batchReadings)
        latestDeltaTick = result.deltaTick
        activeAnomalies = result.anomalies
        notificationManager.syncAnomalies(result.anomalies)
        captureEnvelopeEvents(deltaTick: result.deltaTick, anomalies: result.anomalies)

        let baselineOutput = await baseliner.process(
            readings: result.conditioned,
            hasActiveDTCs: !dtcs.isEmpty,
            hasExternalAnomalies: !result.anomalies.isEmpty
        )
        baselineAlerts = baselineOutput.alerts
        baselineSummary = baselineOutput.summary

        await telemetryEngine.ingest(result.conditioned)
        let snap = await telemetryEngine.currentSnapshot()
        await recorder.recordDecodedReadings(result.conditioned, currentHz: snap.samplingHz)
        evaluateAlerts(snapshot: snap)

        let ignition = await ignitionMonitor.evaluate(
            rpm: snap.values["01:0C"],
            voltage: snap.values["01:42"],
            timestamp: Date().timeIntervalSince1970
        )
        if ignition.shouldEnterLowPowerSleep {
            lastIgnitionNote = ignition.reason
            await recorder.recordDiagnosticEvent(
                DiagnosticEventRecord(
                    category: .connection,
                    severity: .info,
                    command: capabilityMatrix?.adapter.supportsLowPowerSleep == true ? "STSL" : nil,
                    message: ignition.reason ?? "Ignition off detected; finalizing trip"
                )
            )
            if capabilityMatrix?.adapter.supportsLowPowerSleep == true {
                _ = try? await client.sendCommand("STSL", timeoutSeconds: 1.0)
            }
            Task { await self.disconnect() }
        }
    }

    private func captureEnvelopeEvents(deltaTick: DeltaTelemetryTick?, anomalies: [ActiveAnomalyState]) {
        let nowMs = Int64(Date().timeIntervalSince(sessionStartedAt) * 1000.0)
        if let tick = deltaTick, !tick.deltas.isEmpty || tick.isKeyframe {
            envelopeSeq += 1
            sessionDeltaEvents.append(
                EnvelopeEvent(
                    seq: envelopeSeq,
                    tsOffsetMs: nowMs,
                    type: tick.isKeyframe ? "keyframe" : "delta",
                    deltas: tick.deltas,
                    metric: nil,
                    severity: nil,
                    value: nil
                )
            )
        }

        let currentIds = Set(anomalies.map(\.id))
        for anomaly in anomalies where !previousAnomalyIds.contains(anomaly.id) {
            envelopeSeq += 1
            sessionDeltaEvents.append(
                EnvelopeEvent(
                    seq: envelopeSeq,
                    tsOffsetMs: nowMs,
                    type: "anomaly",
                    deltas: nil,
                    metric: anomaly.spec.sensorId,
                    severity: "critical",
                    value: anomaly.currentValue
                )
            )
        }
        previousAnomalyIds = currentIds
    }

    // MARK: - Unified Sync Envelope & Background Upload

    private func enqueueSyncEnvelope(for manifest: TripManifest) async {
        let details = await tripRepository.loadDiagnosticDetails(for: manifest.tripId)
        let ambient = telemetryPublisher.snapshot.values["01:46"]
        let syncMode = config.isLocalOnlyPrivacyEnabled ? "offline_batch" : "live_stream"
        let envelope = UnifiedEnvelopeBuilder.build(
            manifest: manifest,
            capabilityMatrix: capabilityMatrix,
            samples: details.samples,
            deltaEvents: sessionDeltaEvents,
            ambientTempC: ambient,
            syncMode: syncMode
        )
        try? await syncQueue.enqueue(envelope)
        await syncQueue.evictAckedIfNeeded()
        await refreshSyncStats()
        scheduleBackgroundSyncIfNeeded()
    }

    func refreshSyncStats() async {
        let counts = await syncQueue.allCounts()
        pendingSyncCount = counts.pending
        syncStorageBytes = counts.totalBytes
    }

    @discardableResult
    func flushSyncQueueNow() async -> Int {
        guard !config.isLocalOnlyPrivacyEnabled else {
            await refreshSyncStats()
            return 0
        }
        let uploaded = await syncQueue.flushToCloudIfConfigured(endpointURLString: config.cloudSyncEndpointURL)
        await refreshSyncStats()
        return uploaded
    }

    func scheduleBackgroundSyncIfNeeded() {
        guard !config.isLocalOnlyPrivacyEnabled,
              let url = config.cloudSyncEndpointURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !url.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: SyncQueueRepository.backgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func performBackgroundSyncTask() async {
        _ = await flushSyncQueueNow()
        await refreshSyncStats()
    }

    func clearSafetyNotifications() {
        notificationManager.clearAllAlerts()
        activeAnomalies = []
    }

    func buildEnvelopeJSON(for manifest: TripManifest) async -> String? {
        let details = await tripRepository.loadDiagnosticDetails(for: manifest.tripId)
        let diagEvents: [EnvelopeEvent] = details.events.enumerated().map { idx, ev in
            EnvelopeEvent(
                seq: idx + 1,
                tsOffsetMs: Int64(ev.timestamp.timeIntervalSince(manifest.startedAt) * 1000.0),
                type: ev.category.rawValue,
                deltas: nil,
                metric: ev.command,
                severity: ev.severity.rawValue,
                value: nil
            )
        }
        let envelope = UnifiedEnvelopeBuilder.build(
            manifest: manifest,
            capabilityMatrix: capabilityMatrix,
            samples: details.samples,
            deltaEvents: diagEvents,
            ambientTempC: details.samples.last(where: { $0.sensorId == "01:46" })?.value,
            syncMode: config.isLocalOnlyPrivacyEnabled ? "offline_batch" : "live_stream"
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(envelope) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func pollSingle(_ sensor: OBDSensor, client: ELM327Client, recorder: TripRecorder) async -> DecodedReading? {
        guard !sensor.command.isEmpty else { return nil }
        do {
            let reply = try await client.sendCommand(sensor.command, timeoutSeconds: 1.5)
            return try PIDDecoder.decodeSingleReply(rawReply: reply, sensor: sensor)
        } catch let err as OBDError {
            await recorder.didEncounterError(err, command: sensor.command)
            await telemetryEngine.incrementDroppedSample()
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - Live Custom PID Test & DTCs

    func testCustomPid(_ pid: OBDSensor) async -> String {
        guard let client = elmClient else {
            let demoBytes: [UInt8] = Array(repeating: 0x64, count: 60)
            do {
                let val = try FormulaEvaluator.evaluate(pid.formula, bytes: demoBytes)
                return "Offline formula check (0x64 bytes): \(String(format: "%.\(pid.decimals)f", val)) \(pid.unit)"
            } catch {
                return "Formula error: \(error.localizedDescription)"
            }
        }
        do {
            try await client.setHeader(pid.header.isEmpty ? "7DF" : pid.header)
            let reply = try await client.sendCommand(pid.command, timeoutSeconds: 2.2)
            let reading = try PIDDecoder.decodeSingleReply(rawReply: reply, sensor: pid)
            let hexPreview = reading.rawBytes.prefix(12).map { String(format: "%02X", $0) }.joined(separator: " ")
            return "Reply [\(hexPreview)\(reading.rawBytes.count > 12 ? "…" : "")] → \(String(format: "%.\(pid.decimals)f", reading.value)) \(pid.unit)"
        } catch {
            return error.localizedDescription
        }
    }

    func scanDTCs() async {
        guard let client = elmClient else { return }
        isScanningDTCs = true
        defer { isScanningDTCs = false }
        try? await client.setHeader("7DF")
        var found: [DiagnosticTroubleCode] = []
        if let confirmed = try? await client.sendCommand("03", timeoutSeconds: 2.5) {
            found.append(contentsOf: CANFrameParser.parseDTCs(rawReply: confirmed, isPending: false))
        }
        if let pending = try? await client.sendCommand("07", timeoutSeconds: 2.5) {
            found.append(contentsOf: CANFrameParser.parseDTCs(rawReply: pending, isPending: true))
        }
        dtcs = found
        let baseOut = await baseliner.process(
            readings: [],
            hasActiveDTCs: !found.isEmpty,
            hasExternalAnomalies: !activeAnomalies.isEmpty
        )
        baselineAlerts = baseOut.alerts
        baselineSummary = baseOut.summary
    }

    func clearDTCs() async {
        guard let client = elmClient else { return }
        try? await client.setHeader("7DF")
        _ = try? await client.sendCommand("04", timeoutSeconds: 2.5)
        await scanDTCs()
    }

    // MARK: - Alerts & Config Management

    private func evaluateAlerts(snapshot: TelemetrySnapshot) {
        let units = config.activeUnits
        var nextActive: [String: String] = [:]
        for rule in config.alerts where rule.enabled {
            guard let val = snapshot.values[rule.sensorId], let s = sensor(for: rule.sensorId) else { continue }
            var breached: String?
            if let hi = rule.limitHigh, val >= hi {
                breached = "\(s.shortLabel) high: \(s.formatValue(val, units: units)) \(s.displayUnit(units))"
            } else if let lo = rule.limitLow, val <= lo {
                breached = "\(s.shortLabel) low: \(s.formatValue(val, units: units)) \(s.displayUnit(units))"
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
        if config.theme.isWarnOutOfRangeEnabled {
            for s in allSensors {
                guard let val = snapshot.values[s.id] else { continue }
                let id = "range_\(s.id)"
                if nextActive[id] != nil { continue }
                if let ch = s.criticalHigh, val >= ch {
                    nextActive[id] = "\(s.shortLabel) critical: \(s.formatValue(val, units: units)) \(s.displayUnit(units))"
                } else if let cl = s.criticalLow, val <= cl {
                    nextActive[id] = "\(s.shortLabel) critical: \(s.formatValue(val, units: units)) \(s.displayUnit(units))"
                }
            }
        }
        activeAlertMessages = nextActive
    }

    func deleteAlertRule(id: String) {
        config.alerts.removeAll { $0.id == id }
    }

    func deleteCustomPid(id: String) {
        config.customPids.removeAll { $0.id == id }
    }

    func resetPeaks() {
        Task {
            await telemetryEngine.resetPeaks()
            await telemetryPublisher.refreshImmediately()
        }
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
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else { return false }
        config = decoded
        activePageIndex = 0
        return true
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configKey)
        }
    }
}
