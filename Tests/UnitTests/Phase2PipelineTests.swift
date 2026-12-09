import XCTest
@testable import PulseOBD

final class Phase2PipelineTests: XCTestCase {
    func testTieredSchedulerForegroundVsBackground() async {
        let scheduler = TieredScheduler()
        let rpm = SensorCatalog.standardSensors.first { $0.id == "01:0C" }!     // Tier 0
        let coolant = SensorCatalog.standardSensors.first { $0.id == "01:05" }! // Tier 1
        let fuel = SensorCatalog.standardSensors.first { $0.id == "01:2F" }!    // Tier 2
        let candidates = [rpm, coolant, fuel]

        let t0 = Date(timeIntervalSince1970: 1000)
        let first = await scheduler.dueSensors(from: candidates, now: t0)
        XCTAssertEqual(first.map(\.id), ["01:0C", "01:05", "01:2F"])

        // 100 ms later in foreground: only Tier 0 (RPM) is due
        let t1 = t0.addingTimeInterval(0.1)
        let second = await scheduler.dueSensors(from: candidates, now: t1)
        XCTAssertEqual(second.map(\.id), ["01:0C"])

        // Switch to background: Tier 0 (RPM) must stay paused (0 Hz), Tier 1 due after 6s
        await scheduler.setBackground(true)
        let t2 = t0.addingTimeInterval(7.0)
        let bgDue = await scheduler.dueSensors(from: candidates, now: t2)
        XCTAssertFalse(bgDue.contains(where: { $0.id == "01:0C" }))
        XCTAssertTrue(bgDue.contains(where: { $0.id == "01:05" }))
    }

    func testFuelMedianFilterAndDeadbandRejectsSlosh() async {
        let conditioner = SignalConditioner()
        let t0 = Date(timeIntervalSince1970: 2000)
        await conditioner.reset(now: t0)

        let fuelValues = [65.0, 64.5, 32.0, 65.2, 64.8] // 32.0 is slosh spike
        var lastConditionedFuel = 0.0
        for (i, v) in fuelValues.enumerated() {
            let r = DecodedReading(sensorId: "01:2F", value: v, rawBytes: [], unit: "%", timestamp: t0.addingTimeInterval(Double(i)))
            let out = await conditioner.ingest([r], now: t0.addingTimeInterval(Double(i)))
            lastConditionedFuel = out.conditioned.first?.value ?? 0
        }
        XCTAssertGreaterThan(lastConditionedFuel, 60.0)
    }

    func testHysteresisPreventsAlertOscillation() async {
        let conditioner = SignalConditioner()
        let t0 = Date(timeIntervalSince1970: 3000)
        await conditioner.reset(now: t0)

        // Feed low fuel (12%) across 12s sustain window -> should trigger
        for sec in stride(from: 0.0, through: 12.0, by: 2.0) {
            let r = DecodedReading(sensorId: "01:2F", value: 12.0, rawBytes: [], unit: "%", timestamp: t0.addingTimeInterval(sec))
            _ = await conditioner.ingest([r], now: t0.addingTimeInterval(sec))
        }

        // Hover at 18% (above 15% trigger, below 22% clear) -> must stay active!
        for sec in stride(from: 13.0, through: 25.0, by: 2.0) {
            let r = DecodedReading(sensorId: "01:2F", value: 18.0, rawBytes: [], unit: "%", timestamp: t0.addingTimeInterval(sec))
            let out = await conditioner.ingest([r], now: t0.addingTimeInterval(sec))
            if sec >= 19.0 {
                XCTAssertEqual(out.anomalies.count, 1)
            }
        }

        // Refuel to 25% (>= 22% clear) across median window -> must clear!
        var finalAnomalies: [ActiveAnomalyState] = []
        for sec in stride(from: 26.0, through: 40.0, by: 2.0) {
            let r = DecodedReading(sensorId: "01:2F", value: 25.0, rawBytes: [], unit: "%", timestamp: t0.addingTimeInterval(sec))
            finalAnomalies = await conditioner.ingest([r], now: t0.addingTimeInterval(sec)).anomalies
        }
        XCTAssertTrue(finalAnomalies.isEmpty)
    }

    func testDeltaCompressorEmitsDeltasAndKeyframe() async {
        let conditioner = SignalConditioner()
        let t0 = Date(timeIntervalSince1970: 4000)
        await conditioner.reset(now: t0)

        // First sample emits keyframe (since lastKeyframeAt is .distantPast)
        let r1 = DecodedReading(sensorId: "01:0C", value: 2000, rawBytes: [], unit: "rpm", timestamp: t0)
        let out1 = await conditioner.ingest([r1], now: t0)
        XCTAssertEqual(out1.deltaTick?.isKeyframe, true)

        // Small jitter (+5 rpm < 20 rpm deadband) at +1s -> omitted!
        let r2 = DecodedReading(sensorId: "01:0C", value: 2005, rawBytes: [], unit: "rpm", timestamp: t0.addingTimeInterval(1))
        let out2 = await conditioner.ingest([r2], now: t0.addingTimeInterval(1))
        XCTAssertNil(out2.deltaTick)

        // +31s -> periodic keyframe emitted even without change
        let r3 = DecodedReading(sensorId: "01:0C", value: 2005, rawBytes: [], unit: "rpm", timestamp: t0.addingTimeInterval(31))
        let out3 = await conditioner.ingest([r3], now: t0.addingTimeInterval(31))
        XCTAssertEqual(out3.deltaTick?.isKeyframe, true)
    }

    @MainActor
    func testVSyncDriverInterpolation() async {
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        publisher.enableVSyncInterpolation = true

        let t0 = Date()
        await engine.ingest([
            DecodedReading(sensorId: "01:0C", value: 1000, rawBytes: [], unit: "rpm", timestamp: t0),
            DecodedReading(sensorId: "C:n_gear", value: 2, rawBytes: [], unit: "", timestamp: t0)
        ])
        publisher.stepInterpolation(dt: 0.016, target: engine.doubleBuffer.readLatest())
        XCTAssertEqual(publisher.snapshot.values["01:0C"] ?? 0, 1000, accuracy: 0.01)

        await engine.ingest([
            DecodedReading(sensorId: "01:0C", value: 4000, rawBytes: [], unit: "rpm", timestamp: t0.addingTimeInterval(0.05)),
            DecodedReading(sensorId: "C:n_gear", value: 3, rawBytes: [], unit: "", timestamp: t0.addingTimeInterval(0.05))
        ])
        publisher.stepInterpolation(dt: 0.016, target: engine.doubleBuffer.readLatest())

        let smoothed = publisher.snapshot.values["01:0C"] ?? 0
        XCTAssertGreaterThan(smoothed, 1000)
        XCTAssertLessThan(smoothed, 4000)
        XCTAssertEqual(publisher.snapshot.values["C:n_gear"], 3)
    }
}
