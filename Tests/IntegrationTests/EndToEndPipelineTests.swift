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
}
