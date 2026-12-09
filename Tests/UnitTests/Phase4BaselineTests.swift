import XCTest
@testable import PulseOBD

final class Phase4BaselineTests: XCTestCase {
    func testStage1VehicleFingerprinting() {
        let profile = VehicleNominalProfile.resolve(vin: "KMHLN4DG7RU000001", vehicleName: "2024 Hyundai Elantra N")
        XCTAssertTrue(profile.vehicleKey.hasPrefix("veh_sha256_"))
        XCTAssertFalse(profile.vehicleKey.contains("KMHLN4DG7RU000001"))
        XCTAssertTrue(profile.isTurbocharged)
        XCTAssertEqual(profile.nominalCoolantC, 82.0...98.0)
        XCTAssertEqual(profile.criticalOilTempC, 128.0)
    }

    func testRegimeClassificationAndRobustStatistics() async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("baseline_stats_\(UUID().uuidString)")
        let baseliner = EnvironmentalBaseliner(baseDirectory: tmp, calibrationThresholdPerRegime: 5)
        let t0 = Date(timeIntervalSince1970: 1000)
        await baseliner.configure(vin: "KMHLN4DG7RU000001", vehicleName: "Elantra N", now: t0)

        let rCold = await baseliner.classifyRegime(rpm: 1200, speedKmh: 0, coolantC: 45, now: t0.addingTimeInterval(10))
        XCTAssertEqual(rCold, .coldStart)

        let tWarm = t0.addingTimeInterval(300)
        let rIdle = await baseliner.classifyRegime(rpm: 750, speedKmh: 0, coolantC: 88, now: tWarm)
        XCTAssertEqual(rIdle, .idle)

        let rCity = await baseliner.classifyRegime(rpm: 2100, speedKmh: 45, coolantC: 89, now: tWarm)
        XCTAssertEqual(rCity, .cityStopAndGo)

        let rHwy = await baseliner.classifyRegime(rpm: 2400, speedKmh: 110, coolantC: 90, now: tWarm)
        XCTAssertEqual(rHwy, .highwayCruise)

        let stats = EnvironmentalBaseliner.computeRobustStats([86, 87, 88, 89, 90, 91, 120]) // 120 outlier
        XCTAssertEqual(stats.median, 89.0, accuracy: 0.01)
        XCTAssertEqual(stats.mad, 2.0, accuracy: 0.01)
        XCTAssertLessThan(stats.p95, 115.0)
    }

    func testFaultFreezePreventsAbnormalBaselineAdaptation() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("baseline_freeze_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let baseliner = EnvironmentalBaseliner(baseDirectory: tmp, calibrationThresholdPerRegime: 5)
        let t0 = Date(timeIntervalSince1970: 2000)
        await baseliner.configure(vin: "KMHLN4DG7RU000001", vehicleName: "Elantra N", now: t0)

        // Feed 6 healthy highway samples -> coolant ~88°C
        for i in 0..<6 {
            let now = t0.addingTimeInterval(200 + Double(i))
            let readings = [
                DecodedReading(sensorId: "01:0C", value: 2300, rawBytes: [], unit: "rpm", timestamp: now),
                DecodedReading(sensorId: "01:0D", value: 100, rawBytes: [], unit: "km/h", timestamp: now),
                DecodedReading(sensorId: "01:05", value: 88.0, rawBytes: [], unit: "°C", timestamp: now),
                DecodedReading(sensorId: "01:42", value: 14.3, rawBytes: [], unit: "V", timestamp: now)
            ]
            let out = await baseliner.process(readings: readings, hasActiveDTCs: false, hasExternalAnomalies: false, now: now)
            XCTAssertFalse(out.summary.isAdaptationFrozen)
        }

        let summaryBeforeFault = await baseliner.currentSummary()
        let key = "\(OperatingRegime.highwayCruise.rawValue)|01:05"
        XCTAssertEqual(summaryBeforeFault.regimeStats[key]?.sampleCount, 6)
        XCTAssertEqual(summaryBeforeFault.regimeStats[key]?.median ?? 0, 88.0, accuracy: 0.01)

        // Introduce active DTC + rising coolant 103°C -> MUST freeze adaptation!
        let tFault = t0.addingTimeInterval(250)
        let faultReadings = [
            DecodedReading(sensorId: "01:0C", value: 2300, rawBytes: [], unit: "rpm", timestamp: tFault),
            DecodedReading(sensorId: "01:0D", value: 100, rawBytes: [], unit: "km/h", timestamp: tFault),
            DecodedReading(sensorId: "01:05", value: 103.0, rawBytes: [], unit: "°C", timestamp: tFault)
        ]
        let faultOut = await baseliner.process(readings: faultReadings, hasActiveDTCs: true, hasExternalAnomalies: false, now: tFault)
        XCTAssertTrue(faultOut.summary.isAdaptationFrozen)
        XCTAssertEqual(faultOut.summary.regimeStats[key]?.sampleCount, 6)
        XCTAssertEqual(faultOut.summary.regimeStats[key]?.median ?? 0, 88.0, accuracy: 0.01)
    }

    func testClimateNormalizationAndTieredAlerts() async {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("baseline_alerts_\(UUID().uuidString)")
        let baseliner = EnvironmentalBaseliner(baseDirectory: tmp, calibrationThresholdPerRegime: 5)
        let t0 = Date(timeIntervalSince1970: 3000)
        await baseliner.configure(vin: "KMHLN4DG7RU000001", vehicleName: "Elantra N", now: t0)

        // Arid 40°C summer ambient shifts safe tolerance -> 99°C coolant should NOT trigger alert
        let tHot = t0.addingTimeInterval(200)
        let hotNormal = [
            DecodedReading(sensorId: "01:46", value: 40.0, rawBytes: [], unit: "°C", timestamp: tHot),
            DecodedReading(sensorId: "01:0C", value: 2100, rawBytes: [], unit: "rpm", timestamp: tHot),
            DecodedReading(sensorId: "01:0D", value: 50, rawBytes: [], unit: "km/h", timestamp: tHot),
            DecodedReading(sensorId: "01:05", value: 99.0, rawBytes: [], unit: "°C", timestamp: tHot),
            DecodedReading(sensorId: "01:42", value: 14.1, rawBytes: [], unit: "V", timestamp: tHot)
        ]
        let hotOut = await baseliner.process(readings: hotNormal, hasActiveDTCs: false, hasExternalAnomalies: false, now: tHot)
        XCTAssertEqual(hotOut.summary.climateZone, .aridHot)
        XCTAssertTrue(hotOut.alerts.isEmpty)

        // Feed weak alternator 12.8V sustained > 10s + low fuel 13% -> Tier 2 + Tier 1 alerts
        _ = await baseliner.process(readings: [
            DecodedReading(sensorId: "01:0C", value: 1800, rawBytes: [], unit: "rpm", timestamp: tHot.addingTimeInterval(5)),
            DecodedReading(sensorId: "01:42", value: 12.8, rawBytes: [], unit: "V", timestamp: tHot.addingTimeInterval(5)),
            DecodedReading(sensorId: "01:2F", value: 13.0, rawBytes: [], unit: "%", timestamp: tHot.addingTimeInterval(5))
        ], hasActiveDTCs: false, hasExternalAnomalies: false, now: tHot.addingTimeInterval(5))

        let outAlert = await baseliner.process(readings: [
            DecodedReading(sensorId: "01:0C", value: 1800, rawBytes: [], unit: "rpm", timestamp: tHot.addingTimeInterval(17)),
            DecodedReading(sensorId: "01:42", value: 12.8, rawBytes: [], unit: "V", timestamp: tHot.addingTimeInterval(17)),
            DecodedReading(sensorId: "01:2F", value: 13.0, rawBytes: [], unit: "%", timestamp: tHot.addingTimeInterval(17))
        ], hasActiveDTCs: false, hasExternalAnomalies: false, now: tHot.addingTimeInterval(17))

        XCTAssertEqual(outAlert.alerts.first(where: { $0.sensorId == "01:2F" })?.tier, .info)
        XCTAssertEqual(outAlert.alerts.first(where: { $0.sensorId == "01:42" })?.tier, .attention)

        // Critical 113°C overheating -> Tier 3 urgent
        let outUrgent = await baseliner.process(readings: [
            DecodedReading(sensorId: "01:05", value: 113.0, rawBytes: [], unit: "°C", timestamp: tHot.addingTimeInterval(20))
        ], hasActiveDTCs: false, hasExternalAnomalies: false, now: tHot.addingTimeInterval(20))
        XCTAssertEqual(outUrgent.alerts.first(where: { $0.sensorId == "01:05" })?.tier, .urgent)
    }

    func testBaselinePersistenceAcrossSessions() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("baseline_persist_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let b1 = EnvironmentalBaseliner(baseDirectory: tmp, calibrationThresholdPerRegime: 3)
        let t0 = Date(timeIntervalSince1970: 5000)
        await b1.configure(vin: "KMHLN4DG7RU000001", vehicleName: "Elantra N", now: t0)
        for i in 0..<4 {
            let t = t0.addingTimeInterval(200 + Double(i))
            _ = await b1.process(readings: [
                DecodedReading(sensorId: "01:0C", value: 2500, rawBytes: [], unit: "rpm", timestamp: t),
                DecodedReading(sensorId: "01:0D", value: 95, rawBytes: [], unit: "km/h", timestamp: t),
                DecodedReading(sensorId: "01:05", value: 90.0, rawBytes: [], unit: "°C", timestamp: t)
            ], hasActiveDTCs: false, hasExternalAnomalies: false, now: t)
        }
        await b1.flushToDisk()

        let b2 = EnvironmentalBaseliner(baseDirectory: tmp, calibrationThresholdPerRegime: 3)
        await b2.configure(vin: "KMHLN4DG7RU000001", vehicleName: "Elantra N", now: t0.addingTimeInterval(1000))
        let reloaded = await b2.currentSummary()
        XCTAssertEqual(reloaded.totalSamplesCollected, 4)
        XCTAssertTrue(reloaded.isCalibrated)
    }
}
