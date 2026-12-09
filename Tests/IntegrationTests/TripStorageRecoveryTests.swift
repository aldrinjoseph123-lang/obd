import XCTest
@testable import PulseOBD

final class TripStorageRecoveryTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBDTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testRawBinaryWriterAndCrashTailRecovery() async throws {
        let rawURL = tempDir.appendingPathComponent("raw_capture.bin")
        let writer = try RawDataWriter(fileURL: rawURL)
        try await writer.append(TransportByteFrame(direction: .outgoingWrite, payload: Data("010C\r".utf8), note: "010C"))
        try await writer.append(TransportByteFrame(direction: .incomingNotify, payload: Data("7E804410C1AF8\r>".utf8), note: "rx"))
        try await writer.close()

        // Append corrupted partial frame tail to simulate crash mid-write
        let handle = try FileHandle(forUpdating: rawURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x01, 0x02, 0x03, 0x04]))
        try handle.close()

        let frames = try RawCaptureReader.readAllFrames(from: rawURL)
        XCTAssertEqual(frames.count, 2)
        XCTAssertEqual(String(data: frames[0].payload, encoding: .utf8), "010C\r")
        XCTAssertEqual(frames[1].direction, .incomingNotify)
    }

    @MainActor
    func testInterruptedTripRecoveryAndProtectedLastTrip() async throws {
        let repo = TripRepository(baseDirectory: tempDir)

        // 1. Create a completed trip (protected last successful trip)
        let completedRec = try repo.createTripRecorder(adapterName: "vLinker", transportKind: .simulator, vehicleName: "Elantra N")
        await completedRec.didReceiveRawFrame(TransportByteFrame(direction: .outgoingWrite, payload: Data("010C\r".utf8), note: "010C"))
        await completedRec.recordDecodedReadings([DecodedReading(sensorId: "01:0C", value: 2500, rawBytes: [0x27, 0x10], unit: "rpm", timestamp: Date())], currentHz: 10)
        let (completedManifest, integrity) = await completedRec.finalize(status: .completed)
        XCTAssertTrue(integrity.isValid)

        // 2. Create an unfinalized trip (simulates crash / force termination before finalize())
        let crashedRec = try repo.createTripRecorder(adapterName: "vLinker", transportKind: .liveBLE, vehicleName: "Elantra N")
        let crashedId = await crashedRec.manifest.tripId
        await crashedRec.didReceiveRawFrame(TransportByteFrame(direction: .outgoingWrite, payload: Data("010D\r".utf8), note: "010D"))
        await crashedRec.recordDecodedReadings([DecodedReading(sensorId: "01:0D", value: 65, rawBytes: [0x41], unit: "km/h", timestamp: Date())], currentHz: 8)
        // Force flush without finalize
        let sqliteURL = crashedRec.tripDirectory.appendingPathComponent("telemetry.sqlite")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sqliteURL.path))

        // 3. Reload repository -> crashed trip should be recovered as .interrupted
        await repo.recoverAndReload()
        XCTAssertTrue(repo.recoveredTripIds.contains(crashedId))
        XCTAssertEqual(repo.trips.first(where: { $0.tripId == crashedId })?.status, .interrupted)

        // 4. Separate failed connection attempt must NOT overwrite lastSuccessfulTrip
        repo.beginConnectionAttempt(adapterName: "BadAdapter")
        repo.finishConnectionAttempt(outcome: "Failed: Timeout")
        XCTAssertEqual(repo.lastSuccessfulTrip?.tripId, completedManifest.tripId)
    }
}
