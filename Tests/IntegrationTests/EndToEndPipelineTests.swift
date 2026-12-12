import XCTest
@testable import PulseOBD

final class EndToEndPipelineTests: XCTestCase {
    @MainActor
    func testFullPipelineSimulatorSessionToReplayAndSyncEnvelope() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBD_E2E_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let repo = TripRepository(baseDirectory: tmpDir)
        let syncQueue = SyncQueueRepository(baseDirectory: tmpDir)
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        let replay = ReplayController(telemetryEngine: engine, telemetryPublisher: publisher)
        let conditioner = SignalConditioner()
        let scheduler = TieredScheduler()
        let baseliner = EnvironmentalBaseliner(baseDirectory: tmpDir, calibrationThresholdPerRegime: 3)

        let transport = SimulatorTransport()
        let recorder = try repo.createTripRecorder(
            adapterName: await transport.adapterName,
            transportKind: .simulator,
            vehicleName: "2024 Hyundai Elantra N"
        )
        let client = ELM327Client(transport: transport, observer: recorder)

        // Phase 1: Dual-Layer Validation Handshake (VIN, protocol, Mode 01 & Mode 22 gating)
        let matrix = try await ValidationHandshake.run(
            client: client,
            adapterName: "Simulator",
            transportKind: .simulator,
            candidateExtendedSensors: SensorCatalog.elantraNPack
        ) { _ in }
        XCTAssertEqual(matrix.vehicle.vin, "KMHLN4DG7RU000001")
        XCTAssertTrue(matrix.adapter.isSTNChipset)
        XCTAssertTrue(matrix.extendedTelemetryEnabled)

        await recorder.updateAdapterMetadata(
            firmware: matrix.adapter.firmwareIdentifier,
            protocolName: matrix.vehicle.protocolDescription,
            supportedPIDs: Array(matrix.activeStandardPIDs)
        )
        await baseliner.configure(vin: matrix.vehicle.vin, vehicleName: "2024 Hyundai Elantra N")

        // Phase 2 & 4: Tiered scheduling -> Batched Mode 01 -> Conditioning -> TelemetryEngine -> Baseliner -> Recorder
        let rpmSensor = SensorCatalog.standardSensors.first { $0.id == "01:0C" }!
        let coolantSensor = SensorCatalog.standardSensors.first { $0.id == "01:05" }!
        let due = await scheduler.dueSensors(from: [rpmSensor, coolantSensor], now: Date())
        XCTAssertEqual(due.count, 2)

        let batchedReply = try await client.sendCommand("010C05")
        let decoded = PIDDecoder.decodeBatchedMode01(rawReply: batchedReply, sensors: [rpmSensor, coolantSensor])
        XCTAssertFalse(decoded.readings.isEmpty)

        let cond = await conditioner.ingest(decoded.readings)
        await engine.ingest(cond.conditioned)
        let snap = await engine.currentSnapshot()
        await recorder.recordDecodedReadings(cond.conditioned, currentHz: snap.samplingHz)

        let baseOut = await baseliner.process(readings: cond.conditioned, hasActiveDTCs: false, hasExternalAnomalies: false)
        await baseliner.flushToDisk()

        // Finalize trip & enqueue Phase 3 UnifiedSyncEnvelope
        let (manifest, integrity) = await recorder.finalize(status: .completed)
        XCTAssertTrue(integrity.isValid)
        XCTAssertGreaterThan(manifest.sampleCount, 0)

        await client.stop()
        await repo.recoverAndReload()

        let details = await repo.loadDiagnosticDetails(for: manifest.tripId)
        let envelope = UnifiedEnvelopeBuilder.build(
            manifest: manifest,
            capabilityMatrix: matrix,
            samples: details.samples,
            deltaEvents: [],
            ambientTempC: baseOut.summary.ambientTempC,
            syncMode: "offline_batch"
        )
        try await syncQueue.enqueue(envelope)
        let syncCounts = await syncQueue.allCounts()
        XCTAssertEqual(syncCounts.pending, 1)

        // Verify optional capability probes like STI don't false-trigger replay failure breakpoints
        await replay.loadTrip(
            manifest: manifest,
            exchanges: details.exchanges,
            sensors: SensorCatalog.standardSensors + SensorCatalog.elantraNPack
        )
        XCTAssertFalse(replay.steps.isEmpty)
        XCTAssertEqual(replay.steps.filter { $0.exchange.command == "STI" && $0.hasFailure }.count, 0)
    }

    func testUnexpectedTransportClosureTriggersDisconnectCallback() async throws {
        let transport = SimulatorTransport()
        let client = ELM327Client(transport: transport)
        let exp = expectation(description: "Unexpected disconnect callback fires")
        await client.setOnUnexpectedDisconnect {
            exp.fulfill()
        }
        await client.startListening()
        await transport.disconnect()
        await fulfillment(of: [exp], timeout: 2.0)
    }

    @MainActor
    func testInteractiveUnitsAlertsCustomPidsAndDashboardMutations() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBD_Interactive_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)

        let ble = LiveBLEManager()
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        let repo = TripRepository(baseDirectory: tmpDir)
        let replay = ReplayController(telemetryEngine: engine, telemetryPublisher: publisher)
        let metricKit = MetricKitObserver()
        let syncQueue = SyncQueueRepository(baseDirectory: tmpDir)
        let notif = SafetyNotificationManager()
        let session = SessionManager(
            bleManager: ble,
            telemetryEngine: engine,
            telemetryPublisher: publisher,
            tripRepository: repo,
            replayController: replay,
            metricKitObserver: metricKit,
            syncQueue: syncQueue,
            notificationManager: notif
        )

        // 1. Verify DetailedUnitPrefs boost conversions (bar, psi, kPa) + round-trip metric conversion
        let boostSensor = session.sensor(for: "derived:boost")!
        var prefs = DetailedUnitPrefs.allMetric
        XCTAssertEqual(prefs.boost, "bar")
        XCTAssertEqual(boostSensor.displayUnit(prefs), "bar")
        XCTAssertEqual(boostSensor.displayValue(120.0, units: prefs), 1.20, accuracy: 0.001)
        XCTAssertEqual(boostSensor.formatValue(120.0, units: prefs), "1.20")
        XCTAssertEqual(boostSensor.metricValue(fromDisplayValue: 1.50, units: prefs), 150.0, accuracy: 0.01)

        prefs.boost = "psi"
        XCTAssertEqual(boostSensor.displayUnit(prefs), "psi")
        XCTAssertEqual(boostSensor.displayValue(100.0, units: prefs), 14.50377, accuracy: 0.01)
        XCTAssertEqual(boostSensor.metricValue(fromDisplayValue: 14.50377, units: prefs), 100.0, accuracy: 0.05)

        prefs.temperature = "°F"
        let oilSensor = session.sensor(for: "C:n_oil")!
        XCTAssertEqual(oilSensor.displayUnit(prefs), "°F")
        XCTAssertEqual(oilSensor.displayValue(100.0, units: prefs), 212.0, accuracy: 0.01)
        XCTAssertEqual(oilSensor.metricValue(fromDisplayValue: 212.0, units: prefs), 100.0, accuracy: 0.01)

        // 2. Verify warnOutOfRange default & persistence
        XCTAssertTrue(session.config.theme.isWarnOutOfRangeEnabled)
        session.config.theme.warnOutOfRange = false
        XCTAssertFalse(session.config.theme.isWarnOutOfRangeEnabled)

        // 3. Verify extraMonitoredSensorIds & Alert/CustomPID mutations
        session.extraMonitoredSensorIds = ["01:5C", "01:3C"]
        XCTAssertEqual(session.extraMonitoredSensorIds.count, 2)

        let beforeAlerts = session.config.alerts.count
        let newAlert = AlertRule(id: "test_alert_1", sensorId: "01:05", enabled: true, limitHigh: 110, limitLow: nil)
        session.config.alerts.append(newAlert)
        XCTAssertEqual(session.config.alerts.count, beforeAlerts + 1)
        session.deleteAlertRule(id: "test_alert_1")
        XCTAssertEqual(session.config.alerts.count, beforeAlerts)

        let beforePids = session.config.customPids.count
        let custom = OBDSensor(
            id: "C:test_pid", name: "Test Oil", shortLabel: "Test",
            command: "221234", header: "7E0", formula: "A-40",
            unit: "°C", unitKind: .tempC, category: .custom,
            minValue: 0, maxValue: 150, decimals: 0,
            isCustom: true, isElantraNPack: false, notes: ""
        )
        session.config.customPids.append(custom)
        XCTAssertNotNil(session.sensor(for: "C:test_pid"))
        session.deleteCustomPid(id: "C:test_pid")
        XCTAssertEqual(session.config.customPids.count, beforePids)

        await syncQueue.close()
        try? FileManager.default.removeItem(at: tmpDir)
    }
}
