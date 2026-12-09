import Foundation
import CryptoKit

/// Captures raw transport bytes, ELM327 command/response exchanges, decoded PIDs, and diagnostic events continuously during a session.
actor TripRecorder: ELM327ProtocolObserver {
    nonisolated let tripDirectory: URL
    private(set) var manifest: TripManifest

    private let rawWriter: RawDataWriter
    private let sqliteStore: TripSQLiteStore

    private var recordedPIDSet: Set<String> = []
    private var lastManifestFlush = Date()
    private var lastSpeedUpdate: Date?
    private var droppedSamples = 0
    private var hzAccumulator: [Double] = []

    init(
        tripId: String,
        directory: URL,
        adapterName: String,
        transportKind: TransportKind,
        vehicleName: String
    ) throws {
        self.tripDirectory = directory
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )

        let rawURL = directory.appendingPathComponent("raw_capture.bin")
        let sqliteURL = directory.appendingPathComponent("telemetry.sqlite")
        self.rawWriter = try RawDataWriter(fileURL: rawURL)
        self.sqliteStore = try TripSQLiteStore(fileURL: sqliteURL)

        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        self.manifest = TripManifest(
            tripId: tripId,
            schemaVersion: 2,
            appVersion: appVersion,
            adapterName: adapterName,
            transportKind: transportKind,
            vehicleName: vehicleName,
            protocolName: "Detecting…",
            firmware: "Detecting…",
            startedAt: Date(),
            endedAt: nil,
            durationSec: 0,
            status: .recording,
            supportedPIDs: [],
            recordedPIDIds: [],
            maxRpm: 0,
            maxSpeedKmh: 0,
            maxBoostKpa: -100,
            maxOilTempC: nil,
            distanceKm: 0,
            sampleCount: 0,
            exchangeCount: 0,
            diagnosticEventCount: 0,
            averageSamplingHz: 0,
            droppedSamples: 0,
            pinned: false,
            lastUpdatedAt: Date()
        )
        try Self.writeManifest(self.manifest, to: directory)
    }

    // MARK: - ELM327ProtocolObserver

    func didReceiveRawFrame(_ frame: TransportByteFrame) async {
        try? await rawWriter.append(frame)
    }

    func didCompleteExchange(_ exchange: ELM327Exchange) async {
        await sqliteStore.enqueueExchange(exchange)
        manifest.exchangeCount += 1
        if Date().timeIntervalSince(lastManifestFlush) > 3.0 {
            await persistIncrementalManifest()
        }
    }

    func didEncounterError(_ error: OBDError, command: String?) async {
        let category: DiagnosticCategory
        switch error {
        case .bluetoothUnavailable, .adapterNotFound, .gattDiscoveryFailed, .notConnected:
            category = .connection
        case .commandTimeout, .adapterRejected:
            category = .elm327
        case .noData, .malformedReply:
            category = .parser
        case .formulaFailed:
            category = .formula
        case .storageFailure:
            category = .storage
        case .cancelled:
            return
        }
        let event = DiagnosticEventRecord(
            category: category,
            severity: category == .parser ? .warning : .error,
            command: command,
            message: error.localizedDescription
        )
        await recordDiagnosticEvent(event)
    }

    // MARK: - Telemetry & Metadata Updates

    func updateAdapterMetadata(firmware: String, protocolName: String, supportedPIDs: [String]) async {
        manifest.firmware = firmware
        manifest.protocolName = protocolName
        manifest.supportedPIDs = supportedPIDs.sorted()
        await persistIncrementalManifest()
    }

    func recordDecodedReadings(_ readings: [DecodedReading], currentHz: Double) async {
        guard !readings.isEmpty else { return }
        await sqliteStore.enqueueSamples(readings)
        manifest.sampleCount += readings.count

        let now = Date()
        for r in readings {
            recordedPIDSet.insert(r.sensorId)
            switch r.sensorId {
            case "01:0C":
                manifest.maxRpm = max(manifest.maxRpm, r.value)
            case "01:0D":
                manifest.maxSpeedKmh = max(manifest.maxSpeedKmh, r.value)
                if let prev = lastSpeedUpdate {
                    let dtHours = max(0, min(0.01, now.timeIntervalSince(prev) / 3600.0))
                    manifest.distanceKm += max(0, r.value) * dtHours
                }
                lastSpeedUpdate = now
            case "derived:boost", "C:n_tp":
                manifest.maxBoostKpa = max(manifest.maxBoostKpa, r.value)
            case "C:n_oil", "01:5C":
                manifest.maxOilTempC = max(manifest.maxOilTempC ?? r.value, r.value)
            default:
                break
            }
        }
        if currentHz > 0 {
            hzAccumulator.append(currentHz)
            manifest.averageSamplingHz = hzAccumulator.reduce(0, +) / Double(hzAccumulator.count)
        }
        if manifest.sampleCount <= 5 || Date().timeIntervalSince(lastManifestFlush) > 2.5 {
            await persistIncrementalManifest()
        }
    }

    func recordDroppedSample() async {
        droppedSamples += 1
        manifest.droppedSamples = droppedSamples
    }

    func recordDiagnosticEvent(_ event: DiagnosticEventRecord) async {
        await sqliteStore.enqueueEvent(event)
        manifest.diagnosticEventCount += 1
        await persistIncrementalManifest()
    }

    func finalize(status: TripLifecycleStatus = .completed) async -> (TripManifest, TripIntegrity) {
        manifest.status = status
        manifest.endedAt = Date()
        manifest.durationSec = max(0, (manifest.endedAt ?? Date()).timeIntervalSince(manifest.startedAt))
        manifest.recordedPIDIds = Array(recordedPIDSet).sorted()
        manifest.lastUpdatedAt = Date()

        try? await rawWriter.close()
        try? await sqliteStore.flushBatch()
        let counts = await sqliteStore.counts()
        await sqliteStore.close()

        let rawURL = tripDirectory.appendingPathComponent("raw_capture.bin")
        let sqliteURL = tripDirectory.appendingPathComponent("telemetry.sqlite")
        let rawSize = (try? FileManager.default.attributesOfItem(atPath: rawURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let rawCount = await rawWriter.frameCount

        manifest.sampleCount = max(manifest.sampleCount, counts.samples)
        manifest.exchangeCount = max(manifest.exchangeCount, counts.exchanges)
        manifest.diagnosticEventCount = max(manifest.diagnosticEventCount, counts.events)
        try? Self.writeManifest(manifest, to: tripDirectory)

        let integrity = TripIntegrity(
            status: status,
            rawFrameCount: rawCount,
            rawBytesLength: rawSize,
            sqliteSampleCount: counts.samples,
            sqliteExchangeCount: counts.exchanges,
            diagnosticEventCount: counts.events,
            rawCaptureSHA256: sha256Hex(fileURL: rawURL),
            sqliteSHA256: sha256Hex(fileURL: sqliteURL),
            validatedAt: Date()
        )
        try? writeIntegrity(integrity)
        return (manifest, integrity)
    }

    private func persistIncrementalManifest() async {
        try? await rawWriter.flush()
        try? await sqliteStore.flushBatch()
        manifest.durationSec = max(0, Date().timeIntervalSince(manifest.startedAt))
        manifest.recordedPIDIds = Array(recordedPIDSet).sorted()
        manifest.lastUpdatedAt = Date()
        try? Self.writeManifest(manifest, to: tripDirectory)
        lastManifestFlush = Date()
    }

    private static func writeManifest(_ manifest: TripManifest, to tripDirectory: URL) throws {
        let url = tripDirectory.appendingPathComponent("manifest.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func writeIntegrity(_ integrity: TripIntegrity) throws {
        let url = tripDirectory.appendingPathComponent("integrity.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(integrity)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func sha256Hex(fileURL: URL) -> String {
        guard let data = try? Data(contentsOf: fileURL) else { return "" }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
