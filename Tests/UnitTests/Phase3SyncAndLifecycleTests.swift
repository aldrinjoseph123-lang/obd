import XCTest
@testable import PulseOBD

final class Phase3SyncAndLifecycleTests: XCTestCase {
    private func sampleManifest(tripId: String) -> TripManifest {
        let now = Date(timeIntervalSince1970: 1_796_800_000)
        return TripManifest(
            tripId: tripId,
            schemaVersion: 2,
            appVersion: "2.0.0",
            adapterName: "OBDLink CX",
            transportKind: .liveBLE,
            vehicleName: "2024 Hyundai Elantra N",
            protocolName: "ISO 15765-4 CAN 11/500",
            firmware: "STN2255 v5.6.5",
            startedAt: now,
            endedAt: now.addingTimeInterval(60),
            durationSec: 60,
            status: .completed,
            supportedPIDs: ["01:0C", "01:05", "01:42"],
            recordedPIDIds: ["01:0C", "01:05"],
            maxRpm: 4200,
            maxSpeedKmh: 95,
            maxBoostKpa: 185,
            maxOilTempC: 102,
            distanceKm: 1.4,
            sampleCount: 4,
            exchangeCount: 4,
            diagnosticEventCount: 0,
            averageSamplingHz: 15.0,
            droppedSamples: 0,
            pinned: false,
            lastUpdatedAt: now
        )
    }

    func testUnifiedEnvelopeColumnarCompressionRoundTrip() {
        let manifest = sampleManifest(tripId: "trip_phase3_001")
        let base = manifest.startedAt
        let samples: [StoredTelemetrySample] = [
            StoredTelemetrySample(id: 1, timestamp: base, sensorId: "01:0C", rawHex: "0DAC", value: 875.0, unit: "rpm"),
            StoredTelemetrySample(id: 2, timestamp: base.addingTimeInterval(0.1), sensorId: "01:05", rawHex: "80", value: 88.0, unit: "°C"),
            StoredTelemetrySample(id: 3, timestamp: base.addingTimeInterval(0.2), sensorId: "01:0C", rawHex: "1F40", value: 2000.0, unit: "rpm"),
            StoredTelemetrySample(id: 4, timestamp: base.addingTimeInterval(0.3), sensorId: "01:05", rawHex: "82", value: 90.0, unit: "°C")
        ]
        let adapter = AdapterCapabilityProfile(
            adapterName: "OBDLink CX",
            transportKind: .liveBLE,
            firmwareIdentifier: "ELM327 v1.5",
            stnVersion: "STN2255 v5.6.5",
            isSTNChipset: true,
            supportsLongMessages: true,
            supportsFlowControl: true,
            supportsMultiFrameISOTP: true,
            supportsLowPowerSleep: true,
            requiresManualUnplug: false,
            measuredLatencyMs: 14.0,
            estimatedMaxPidsPerSec: 30.0
        )
        let vehicle = VehicleCapabilityProfile(
            vin: "KMHLN4DG7RU000001",
            calibrationId: "CN7N20T001",
            protocolDescription: "ISO 15765-4 CAN",
            supportedMode01PIDs: ["01:0C", "01:05"],
            verifiedExtendedPIDs: ["C:n_oil"]
        )
        let matrix = ValidationHandshake.computeMatrix(adapter: adapter, vehicle: vehicle)

        let envelope = UnifiedEnvelopeBuilder.build(
            manifest: manifest,
            capabilityMatrix: matrix,
            samples: samples,
            deltaEvents: [
                EnvelopeEvent(seq: 1, tsOffsetMs: 0, type: "keyframe", deltas: ["01:0C": 875.0], metric: nil, severity: nil, value: nil)
            ],
            ambientTempC: 24.0,
            syncMode: "offline_batch"
        )

        XCTAssertEqual(envelope.envelopeVersion, "2.0")
        XCTAssertTrue(envelope.metadata.vehicleId.hasPrefix("veh_sha256_"))
        XCTAssertFalse(envelope.metadata.vehicleId.contains("KMHLN4DG7RU000001"))
        XCTAssertEqual(envelope.metadata.ambientContext.regionClimate, "temperate")
        XCTAssertEqual(envelope.timeseries.encoding, "columnar_dod_zlib")
        XCTAssertEqual(envelope.timeseries.sampleCount, 4)

        let decodedTs = UnifiedEnvelopeBuilder.decodeTimestamps(from: envelope.timeseries)
        XCTAssertEqual(decodedTs.count, 4)
        XCTAssertEqual(decodedTs[1] - decodedTs[0], 100)

        let rpmB64 = envelope.timeseries.channels["01:0C"] ?? ""
        let rpmValues = UnifiedEnvelopeBuilder.decodeChannelValues(base64: rpmB64, expectedCount: 2)
        XCTAssertEqual(rpmValues, [875.0, 2000.0])
    }

    func testSyncQueuePersistenceAckAndQuotaEviction() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("syncqueue_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let repo = SyncQueueRepository(baseDirectory: tmpDir)
        let e1 = UnifiedEnvelopeBuilder.build(
            manifest: sampleManifest(tripId: "trip_1"),
            capabilityMatrix: nil,
            samples: [StoredTelemetrySample(id: 1, timestamp: Date(), sensorId: "01:0C", rawHex: "", value: 1200, unit: "rpm")],
            deltaEvents: [],
            ambientTempC: 21.0
        )
        let e2 = UnifiedEnvelopeBuilder.build(
            manifest: sampleManifest(tripId: "trip_2"),
            capabilityMatrix: nil,
            samples: [StoredTelemetrySample(id: 2, timestamp: Date(), sensorId: "01:0C", rawHex: "", value: 1500, unit: "rpm")],
            deltaEvents: [],
            ambientTempC: 22.0
        )

        try await repo.enqueue(e1)
        try await repo.enqueue(e2)

        let counts1 = await repo.allCounts()
        XCTAssertEqual(counts1.pending, 2)
        XCTAssertEqual(counts1.acked, 0)

        await repo.markAcked(id: "trip_1_offline_batch")
        let pendingAfterAck = await repo.pendingEnvelopes()
        XCTAssertEqual(pendingAfterAck.map(\.tripId), ["trip_2"])

        // Force tiny quota so acked trip_1 must be evicted while unacked trip_2 remains untouched
        await repo.evictAckedIfNeeded(quotaBytes: 100)
        let counts2 = await repo.allCounts()
        XCTAssertEqual(counts2.pending, 1)
        XCTAssertEqual(counts2.acked, 0)
    }

    func testIgnitionMonitorLowVoltageAndRecovery() async {
        let monitor = IgnitionMonitor(voltageThreshold: 12.75, rpmThreshold: 50, shutdownSustainSeconds: 20, linkTimeoutSeconds: 60)

        // Alternator charging -> stays active
        let e0 = await monitor.evaluate(rpm: 850, voltage: 14.2, timestamp: 100)
        XCTAssertEqual(e0.state, .active)
        XCTAssertFalse(e0.shouldEnterLowPowerSleep)

        // Engine stopped & resting 12.3V at t=110 -> standby, not yet 20s
        let e1 = await monitor.evaluate(rpm: 0, voltage: 12.3, timestamp: 110)
        XCTAssertEqual(e1.state, .idlingStandby)
        XCTAssertFalse(e1.shouldEnterLowPowerSleep)

        // Brief restart recovers timer
        let eRecover = await monitor.evaluate(rpm: 900, voltage: 14.1, timestamp: 125)
        XCTAssertEqual(eRecover.state, .active)
        XCTAssertFalse(eRecover.shouldEnterLowPowerSleep)

        // Engine off < 12.75V for full >= 20s -> triggers low power shutdown
        _ = await monitor.evaluate(rpm: 0, voltage: 12.4, timestamp: 200)
        let eShutdown = await monitor.evaluate(rpm: 0, voltage: 12.4, timestamp: 221)
        XCTAssertEqual(eShutdown.state, .ignitionOffDetected)
        XCTAssertTrue(eShutdown.shouldEnterLowPowerSleep)
    }

    @MainActor
    func testSafetyNotificationBodyFormatting() {
        let spec = HysteresisSpec(
            sensorId: "01:05",
            isHighAlert: true,
            triggerThreshold: 110,
            clearThreshold: 102,
            sustainSeconds: 10,
            title: "High coolant temperature",
            recommendedAction: "Pull over safely and allow idle cooling."
        )
        let anomaly = ActiveAnomalyState(spec: spec, triggeredAt: Date(), currentValue: 114.5)
        let body = SafetyNotificationManager.formatAlertBody(for: anomaly)
        XCTAssertTrue(body.contains("Cause:"))
        XCTAssertTrue(body.contains("Impact:"))
        XCTAssertTrue(body.contains("Recommended action:"))
    }
}
