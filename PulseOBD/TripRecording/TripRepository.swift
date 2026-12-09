import Foundation
import CryptoKit

/// Manages on-device trip folders, startup crash/interruption recovery, protected last trip,
/// separate connection-attempt diagnostics, retention policy, and bundle export.
@MainActor
final class TripRepository: ObservableObject {
    @Published private(set) var trips: [TripManifest] = []
    @Published private(set) var lastConnectionAttempt: ConnectionAttemptRecord?
    @Published private(set) var totalStorageBytes: Int64 = 0
    @Published private(set) var recoveredTripIds: [String] = []

    let rootTripsURL: URL
    private let lastAttemptURL: URL

    init(baseDirectory: URL? = nil) {
        let docs = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.rootTripsURL = docs.appendingPathComponent("Trips", isDirectory: true)
        self.lastAttemptURL = docs.appendingPathComponent("last_connection_attempt.json")
        try? FileManager.default.createDirectory(
            at: rootTripsURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        loadLastConnectionAttempt()
    }

    var lastSuccessfulTrip: TripManifest? {
        trips.first { $0.status == .completed } ?? trips.first
    }

    func tripDirectory(for tripId: String) -> URL {
        rootTripsURL.appendingPathComponent(tripId, isDirectory: true)
    }

    func createTripRecorder(
        adapterName: String,
        transportKind: TransportKind,
        vehicleName: String
    ) throws -> TripRecorder {
        let df = DateFormatter()
        df.dateFormat = "yyyy_MM_dd_HHmmss"
        let tripId = "Trip_\(df.string(from: Date()))_\(UUID().uuidString.prefix(4))"
        let dir = tripDirectory(for: tripId)
        return try TripRecorder(
            tripId: tripId,
            directory: dir,
            adapterName: adapterName,
            transportKind: transportKind,
            vehicleName: vehicleName
        )
    }

    /// Scans `Trips/`, recovers any unfinalized `recording` trip as `interrupted`, validates integrity, and reloads index.
    func recoverAndReload() async {
        let fm = FileManager.default
        guard let subdirs = try? fm.contentsOfDirectory(at: rootTripsURL, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) else {
            trips = []
            return
        }

        var loaded: [TripManifest] = []
        var recovered: [String] = []

        for dir in subdirs {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  var manifest = try? Self.decoder.decode(TripManifest.self, from: data) else {
                continue
            }

            if manifest.status == .recording {
                // App crashed or was terminated mid-trip: recover all committed SQLite + binary frames and mark interrupted
                manifest.status = .interrupted
                manifest.endedAt = manifest.lastUpdatedAt
                manifest.durationSec = max(0, (manifest.endedAt ?? Date()).timeIntervalSince(manifest.startedAt))

                let sqliteURL = dir.appendingPathComponent("telemetry.sqlite")
                let rawURL = dir.appendingPathComponent("raw_capture.bin")
                if let store = try? TripSQLiteStore(fileURL: sqliteURL) {
                    let c = await store.counts()
                    manifest.sampleCount = max(manifest.sampleCount, c.samples)
                    manifest.exchangeCount = max(manifest.exchangeCount, c.exchanges)
                    manifest.diagnosticEventCount = max(manifest.diagnosticEventCount, c.events + 1)
                    await store.enqueueEvent(
                        DiagnosticEventRecord(
                            timestamp: manifest.lastUpdatedAt,
                            category: .storage,
                            severity: .warning,
                            message: "Session interrupted unexpectedly and recovered on next launch"
                        )
                    )
                    await store.close()
                }
                let rawFramesCount = (try? RawCaptureReader.readAllFrames(from: rawURL).count) ?? 0
                let rawSize = (try? fm.attributesOfItem(atPath: rawURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                let integrity = TripIntegrity(
                    status: .interrupted,
                    rawFrameCount: rawFramesCount,
                    rawBytesLength: rawSize,
                    sqliteSampleCount: manifest.sampleCount,
                    sqliteExchangeCount: manifest.exchangeCount,
                    diagnosticEventCount: manifest.diagnosticEventCount,
                    rawCaptureSHA256: sha256(url: rawURL),
                    sqliteSHA256: sha256(url: sqliteURL),
                    validatedAt: Date()
                )
                try? saveManifest(manifest, to: dir)
                try? saveIntegrity(integrity, to: dir)
                recovered.append(manifest.tripId)
            }
            loaded.append(manifest)
        }

        trips = loaded.sorted { $0.startedAt > $1.startedAt }
        recoveredTripIds = recovered
        recalculateStorageUsage()
    }

    func enforceRetention(maxTrips: Int) {
        let protectedId = lastSuccessfulTrip?.tripId
        let unpinned = trips.filter { !$0.pinned && $0.tripId != protectedId }
        let keepCount = max(1, maxTrips)
        guard trips.count > keepCount else { return }

        let overflow = trips.count - keepCount
        for trip in unpinned.suffix(overflow) {
            deleteTrip(tripId: trip.tripId, allowProtected: false)
        }
    }

    func togglePin(tripId: String) {
        guard let idx = trips.firstIndex(where: { $0.tripId == tripId }) else { return }
        let pinnedCount = trips.filter(\.pinned).count
        if !trips[idx].pinned && pinnedCount >= 10 { return }
        trips[idx].pinned.toggle()
        try? saveManifest(trips[idx], to: tripDirectory(for: tripId))
    }

    func deleteTrip(tripId: String, allowProtected: Bool = true) {
        if !allowProtected && tripId == lastSuccessfulTrip?.tripId {
            return
        }
        try? FileManager.default.removeItem(at: tripDirectory(for: tripId))
        trips.removeAll { $0.tripId == tripId }
        recalculateStorageUsage()
    }

    func loadIntegrity(for tripId: String) -> TripIntegrity? {
        let url = tripDirectory(for: tripId).appendingPathComponent("integrity.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder.decode(TripIntegrity.self, from: data)
    }

    func loadDiagnosticDetails(for tripId: String) async -> (
        frames: [CapturedRawFrame],
        samples: [StoredTelemetrySample],
        exchanges: [StoredProtocolExchange],
        events: [DiagnosticEventRecord]
    ) {
        let dir = tripDirectory(for: tripId)
        let frames = (try? RawCaptureReader.readAllFrames(from: dir.appendingPathComponent("raw_capture.bin"))) ?? []
        let sqliteURL = dir.appendingPathComponent("telemetry.sqlite")
        if let store = try? TripSQLiteStore(fileURL: sqliteURL) {
            let samples = await store.fetchSamples(limit: 4000)
            let exchanges = await store.fetchExchanges(limit: 4000)
            let events = await store.fetchDiagnosticEvents(limit: 1000)
            await store.close()
            return (frames, samples, exchanges, events)
        }
        return (frames, [], [], [])
    }

    /// Exports a portable JSON + diagnostic summary file in `tmp` for iOS Share Sheet without touching the protected trip folder.
    func exportDiagnosticBundle(for tripId: String) async -> URL? {
        guard let manifest = trips.first(where: { $0.tripId == tripId }) else { return nil }
        let details = await loadDiagnosticDetails(for: tripId)
        let integrity = loadIntegrity(for: tripId)

        struct ExportBundle: Codable {
            let manifest: TripManifest
            let integrity: TripIntegrity?
            let exchanges: [ExportExchange]
            let diagnosticEvents: [DiagnosticEventRecord]
            let rawFramePreviews: [ExportRawFrame]
        }
        struct ExportExchange: Codable {
            let timestamp: Date
            let command: String
            let response: String
            let latencyMs: Double
        }
        struct ExportRawFrame: Codable {
            let id: Int
            let timestamp: Date
            let direction: UInt8
            let note: String
            let hex: String
        }

        let bundle = ExportBundle(
            manifest: manifest,
            integrity: integrity,
            exchanges: details.exchanges.map {
                ExportExchange(timestamp: $0.timestamp, command: $0.command, response: $0.response, latencyMs: $0.latencyMs)
            },
            diagnosticEvents: details.events,
            rawFramePreviews: details.frames.prefix(1500).map { f in
                ExportRawFrame(
                    id: f.id,
                    timestamp: f.timestamp,
                    direction: f.direction.rawValue,
                    note: f.note,
                    hex: f.payload.map { String(format: "%02X", $0) }.joined(separator: " ")
                )
            }
        )

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(tripId)_diagnostics.json")
        guard let data = try? Self.encoder.encode(bundle) else { return nil }
        try? data.write(to: outURL, options: .atomic)
        return outURL
    }

    // MARK: - Separate Last Connection Attempt Record

    func beginConnectionAttempt(adapterName: String) {
        lastConnectionAttempt = ConnectionAttemptRecord(
            id: UUID().uuidString,
            startedAt: Date(),
            endedAt: nil,
            adapterName: adapterName,
            outcome: "In progress",
            entries: [ConnectionAttemptLogEntry(level: "info", message: "Starting connection to \(adapterName)")]
        )
        saveLastConnectionAttempt()
    }

    func appendConnectionAttemptLog(level: String, message: String) {
        if lastConnectionAttempt == nil {
            lastConnectionAttempt = ConnectionAttemptRecord(
                id: UUID().uuidString,
                startedAt: Date(),
                endedAt: nil,
                adapterName: "BLE Scanner",
                outcome: "Scanning",
                entries: []
            )
        }
        lastConnectionAttempt?.entries.append(ConnectionAttemptLogEntry(level: level, message: message))
        if let count = lastConnectionAttempt?.entries.count, count > 150 {
            lastConnectionAttempt?.entries.removeFirst(count - 150)
        }
        saveLastConnectionAttempt()
    }

    func finishConnectionAttempt(outcome: String) {
        lastConnectionAttempt?.endedAt = Date()
        lastConnectionAttempt?.outcome = outcome
        saveLastConnectionAttempt()
    }

    private func saveLastConnectionAttempt() {
        guard let record = lastConnectionAttempt,
              let data = try? Self.encoder.encode(record) else { return }
        try? data.write(to: lastAttemptURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func loadLastConnectionAttempt() {
        guard let data = try? Data(contentsOf: lastAttemptURL),
              let decoded = try? Self.decoder.decode(ConnectionAttemptRecord.self, from: data) else { return }
        lastConnectionAttempt = decoded
    }

    private func recalculateStorageUsage() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: rootTripsURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            totalStorageBytes = 0
            return
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        totalStorageBytes = total
    }

    private func saveManifest(_ manifest: TripManifest, to dir: URL) throws {
        let data = try Self.encoder.encode(manifest)
        try data.write(to: dir.appendingPathComponent("manifest.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func saveIntegrity(_ integrity: TripIntegrity, to dir: URL) throws {
        let data = try Self.encoder.encode(integrity)
        try data.write(to: dir.appendingPathComponent("integrity.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func sha256(url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
