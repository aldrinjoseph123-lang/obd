import Foundation

enum TripLifecycleStatus: String, Codable, Sendable {
    case recording
    case completed
    case interrupted
}

struct TripManifest: Identifiable, Codable, Hashable, Sendable {
    var id: String { tripId }
    let tripId: String
    let schemaVersion: Int
    let appVersion: String
    var adapterName: String
    var transportKind: TransportKind
    var vehicleName: String
    var protocolName: String
    var firmware: String
    let startedAt: Date
    var endedAt: Date?
    var durationSec: TimeInterval
    var status: TripLifecycleStatus
    var supportedPIDs: [String]
    var recordedPIDIds: [String]
    var maxRpm: Double
    var maxSpeedKmh: Double
    var maxBoostKpa: Double
    var maxOilTempC: Double?
    var distanceKm: Double
    var sampleCount: Int
    var exchangeCount: Int
    var diagnosticEventCount: Int
    var averageSamplingHz: Double
    var droppedSamples: Int
    var pinned: Bool
    var lastUpdatedAt: Date
}

struct TripIntegrity: Codable, Equatable, Sendable {
    let status: TripLifecycleStatus
    let rawFrameCount: Int
    let rawBytesLength: Int64
    let sqliteSampleCount: Int
    let sqliteExchangeCount: Int
    let diagnosticEventCount: Int
    let rawCaptureSHA256: String
    let sqliteSHA256: String
    let validatedAt: Date

    var isValid: Bool {
        !rawCaptureSHA256.isEmpty && !sqliteSHA256.isEmpty && status != .recording
    }
}

enum DiagnosticSeverity: String, Codable, Sendable {
    case info
    case warning
    case error
}

enum DiagnosticCategory: String, Codable, Sendable {
    case connection
    case elm327
    case parser
    case formula
    case storage
    case performance
}

struct DiagnosticEventRecord: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let timestamp: Date
    let category: DiagnosticCategory
    let severity: DiagnosticSeverity
    let command: String?
    let rawReply: String?
    let message: String
    let correlationId: String

    init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        category: DiagnosticCategory,
        severity: DiagnosticSeverity,
        command: String? = nil,
        rawReply: String? = nil,
        message: String,
        correlationId: String = UUID().uuidString
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.severity = severity
        self.command = command
        self.rawReply = rawReply
        self.message = message
        self.correlationId = correlationId
    }
}

struct StoredTelemetrySample: Identifiable, Hashable, Sendable {
    let id: Int64
    let timestamp: Date
    let sensorId: String
    let rawHex: String
    let value: Double
    let unit: String
}

struct StoredProtocolExchange: Identifiable, Hashable, Sendable {
    let id: Int64
    let timestamp: Date
    let command: String
    let response: String
    let latencyMs: Double
}

struct ConnectionAttemptLogEntry: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let timestamp: Date
    let level: String
    let message: String

    init(id: String = UUID().uuidString, timestamp: Date = Date(), level: String, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

struct ConnectionAttemptRecord: Codable, Equatable, Sendable {
    let id: String
    let startedAt: Date
    var endedAt: Date?
    var adapterName: String
    var outcome: String
    var entries: [ConnectionAttemptLogEntry]
}
