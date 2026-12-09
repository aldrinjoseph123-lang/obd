import XCTest
@testable import PulseOBD

final class ReplayPipelineTests: XCTestCase {
    @MainActor
    func testSimulatorRecordAndOfflineBreakpointReplay() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBDReplay_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = TripRepository(baseDirectory: tempDir)
        let sim = SimulatorTransport()
        let recorder = try repo.createTripRecorder(adapterName: "Sim", transportKind: .simulator, vehicleName: "Elantra N")
        let client = ELM327Client(transport: sim, observer: recorder)

        _ = try await client.initialize(adaptiveTiming: true)
        let rpmReply = try await client.sendCommand("010C")
        let rpmSensor = SensorCatalog.standardSensors.first { $0.id == "01:0C" }!
        let decodedLive = try PIDDecoder.decodeSingleReply(rawReply: rpmReply, sensor: rpmSensor)
        await recorder.recordDecodedReadings([decodedLive], currentHz: 12)

        // Inject a failing command (NO DATA) so breakpoint replay can pause on it
        _ = try? await client.sendCommand("22FFFF")
        await recorder.didEncounterError(.noData(command: "22FFFF"), command: "22FFFF")

        let (manifest, _) = await recorder.finalize(status: .completed)
        await client.stop()

        await repo.recoverAndReload()
        let details = await repo.loadDiagnosticDetails(for: manifest.tripId)
        XCTAssertFalse(details.exchanges.isEmpty)
        XCTAssertFalse(details.frames.isEmpty)

        // Replay through the exact same decoding pipeline + TelemetryEngine
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        let replay = ReplayController(telemetryEngine: engine, telemetryPublisher: publisher)
        await replay.loadTrip(manifest: manifest, exchanges: details.exchanges, sensors: SensorCatalog.standardSensors + SensorCatalog.elantraNPack)

        // Jump to failure (22FFFF) and verify breakpoint triggers
        await replay.jumpToNextFailure()
        XCTAssertNotNil(replay.hitBreakpointReason)
        XCTAssertEqual(replay.currentStep?.exchange.command, "22FFFF")

        // Seek to the 010C step and verify decoded RPM matches live reading
        if let rpmIdx = replay.steps.firstIndex(where: { $0.exchange.command == "010C" }) {
            await replay.seek(to: rpmIdx)
            let snap = await engine.currentSnapshot()
            XCTAssertEqual(snap.values["01:0C"] ?? -1, decodedLive.value, accuracy: 0.01)
        } else {
            XCTFail("Missing 010C exchange in replay")
        }
    }
}
