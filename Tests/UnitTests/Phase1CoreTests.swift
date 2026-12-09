import XCTest
@testable import PulseOBD

final class Phase1CoreTests: XCTestCase {
    func testSPSCRingBufferOverwriteOldestAndLosslessModes() {
        let volatileRing = SPSCRingBuffer<RawOBDFrame>(capacityPowerOfTwo: 4, defaultValue: RawOBDFrame())
        for i in 0..<6 {
            let f = RawOBDFrame(direction: .incomingNotify, commandId: UInt32(i), data: Data([UInt8(i)]))
            XCTAssertTrue(volatileRing.push(f, overwriteOldest: true))
        }
        XCTAssertGreaterThan(volatileRing.overwrittenCount, 0)
        let drained = volatileRing.drainBatch()
        XCTAssertFalse(drained.isEmpty)
        XCTAssertEqual(drained.last?.commandId, 5)

        let losslessRing = SPSCRingBuffer<RawOBDFrame>(capacityPowerOfTwo: 4, defaultValue: RawOBDFrame())
        for i in 0..<4 {
            XCTAssertTrue(losslessRing.push(RawOBDFrame(direction: .diagnosticError, commandId: UInt32(i), data: Data([UInt8(i)])), overwriteOldest: false))
        }
        // 5th push must fail rather than overwrite critical event
        XCTAssertFalse(losslessRing.push(RawOBDFrame(direction: .diagnosticError, commandId: 99, data: Data([99])), overwriteOldest: false))
        XCTAssertEqual(losslessRing.pop()?.commandId, 0)
    }

    func testSPSCRingBufferConcurrentProducerConsumer() {
        let ring = SPSCRingBuffer<RawOBDFrame>(capacityPowerOfTwo: 8192, defaultValue: RawOBDFrame())
        let total = 5000
        let prodDone = expectation(description: "producer")
        let consDone = expectation(description: "consumer")
        let group = DispatchGroup()
        var strictlyMonotonic = true
        var readCount = 0

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            for i in 1...total {
                let frame = RawOBDFrame(monotonicNs: UInt64(i), wallClockOffsetMs: 0, direction: .incomingNotify, commandId: UInt32(i), data: Data([UInt8(i & 0xFF)]))
                ring.push(frame, overwriteOldest: true)
            }
            group.leave()
            prodDone.fulfill()
        }

        DispatchQueue.global(qos: .userInitiated).async {
            var lastId: UInt32 = 0
            let deadline = Date().addingTimeInterval(4.0)
            while readCount < total && Date() < deadline {
                if let frame = ring.pop() {
                    if frame.commandId <= lastId {
                        strictlyMonotonic = false
                    }
                    lastId = frame.commandId
                    readCount += 1
                } else if group.wait(timeout: .now()) == .success {
                    // Drain any remaining items then exit immediately
                    while let tail = ring.pop() {
                        if tail.commandId <= lastId { strictlyMonotonic = false }
                        lastId = tail.commandId
                        readCount += 1
                    }
                    break
                } else {
                    Thread.sleep(forTimeInterval: 0.001)
                }
            }
            consDone.fulfill()
        }

        wait(for: [prodDone, consDone], timeout: 6.0)
        XCTAssertTrue(strictlyMonotonic)
        XCTAssertEqual(readCount, total)
    }

    func testAtomicDoubleBufferSwapAndRead() {
        let db = AtomicDoubleBuffer<Int>(initial: 0)
        db.writeAndSwap(42)
        XCTAssertEqual(db.readLatest(), 42)
        db.writeAndSwap(99)
        XCTAssertEqual(db.readLatest(), 99)
    }

    func testValidationHandshakeOverSimulator() async throws {
        let sim = SimulatorTransport()
        let client = ELM327Client(transport: sim)
        let phaseExpectation = expectation(description: "active mode reached")

        let matrix = try await ValidationHandshake.run(
            client: client,
            adapterName: "vLinker MC+ BLE",
            transportKind: .simulator,
            candidateExtendedSensors: SensorCatalog.elantraNPack
        ) { phase in
            if phase == .activeTelemetryMode {
                phaseExpectation.fulfill()
            }
        }
        await fulfillment(of: [phaseExpectation], timeout: 3.0)

        XCTAssertTrue(matrix.adapter.isSTNChipset)
        XCTAssertTrue(matrix.adapter.supportsMultiFrameISOTP)
        XCTAssertTrue(matrix.adapter.supportsLowPowerSleep)
        XCTAssertEqual(matrix.recommendedBatchSize, 6)
        XCTAssertEqual(matrix.vehicle.vin, "KMHLN4DG7RU000001")
        XCTAssertEqual(matrix.vehicle.calibrationId, "CN7N20T001")
        XCTAssertTrue(matrix.extendedTelemetryEnabled)
        XCTAssertTrue(matrix.activeExtendedPIDs.contains("C:n_oil"))
        await client.stop()
    }

    func testBasicCloneDongleGatesExtendedProbes() async throws {
        let clone = BasicCloneTransport()
        let client = ELM327Client(transport: clone)

        let matrix = try await ValidationHandshake.run(
            client: client,
            adapterName: "Generic ELM327 v2.1",
            transportKind: .liveBLE,
            candidateExtendedSensors: SensorCatalog.elantraNPack
        ) { _ in }

        XCTAssertFalse(matrix.adapter.isSTNChipset)
        XCTAssertFalse(matrix.adapter.supportsMultiFrameISOTP)
        XCTAssertTrue(matrix.adapter.requiresManualUnplug)
        XCTAssertEqual(matrix.recommendedBatchSize, 1)
        XCTAssertFalse(matrix.extendedTelemetryEnabled)
        XCTAssertTrue(matrix.activeExtendedPIDs.isEmpty)
        await client.stop()
    }
}

private actor BasicCloneTransport: OBDTransport {
    let kind: TransportKind = .liveBLE
    var adapterName: String { "Generic ELM327 v2.1" }
    private var cont: AsyncStream<TransportByteFrame>.Continuation?
    nonisolated let byteEvents: AsyncStream<TransportByteFrame>

    init() {
        var captured: AsyncStream<TransportByteFrame>.Continuation?
        self.byteEvents = AsyncStream { c in captured = c }
        self.cont = captured
    }

    func write(_ data: Data) async throws {
        guard let cmd = String(data: data, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() else { return }
        let reply: String
        switch cmd {
        case "ATZ", "ATI": reply = "ELM327 v2.1"
        case "STI", "ATAL", "ATCFC1": reply = "?"
        case "ATE0", "ATL0", "ATS0", "ATH1", "ATAT1", "ATST32", "ATSP0": reply = "OK"
        case "ATFCSD300005": reply = "?"
        case "ATDP": reply = "ISO 15765-4 CAN"
        case "ATRV": reply = "12.6V"
        case "0100": reply = "7E8 06 41 00 88 18 80 00"
        default: reply = "NO DATA"
        }
        if let bytes = (reply + "\r>").data(using: .ascii) {
            cont?.yield(TransportByteFrame(direction: .incomingNotify, payload: bytes, note: "clone"))
        }
    }

    func disconnect() async {
        cont?.finish()
    }
}
