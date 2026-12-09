import Foundation

enum TransportKind: String, Codable, Sendable {
    case liveBLE = "BLE"
    case simulator = "Simulator"
    case replay = "Replay"
}

enum TransportDirection: UInt8, Codable, Sendable {
    case outgoingWrite = 1
    case incomingNotify = 2
    case connectionEvent = 3
    case diagnosticError = 4
}

struct TransportByteFrame: Sendable, Equatable {
    let timestamp: Date
    let direction: TransportDirection
    let payload: Data
    let note: String?

    init(timestamp: Date = Date(), direction: TransportDirection, payload: Data, note: String? = nil) {
        self.timestamp = timestamp
        self.direction = direction
        self.payload = payload
        self.note = note
    }
}

struct DiscoveredAdapter: Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var rssi: Int
    var isLikelyOBD: Bool
    var lastSeen: Date
}

enum OBDError: LocalizedError, Equatable, Sendable {
    case bluetoothUnavailable(String)
    case adapterNotFound
    case gattDiscoveryFailed(String)
    case notConnected
    case commandTimeout(String)
    case adapterRejected(command: String, reply: String)
    case noData(command: String)
    case malformedReply(command: String, raw: String)
    case formulaFailed(sensorId: String, reason: String)
    case storageFailure(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let reason): return "Bluetooth unavailable: \(reason)"
        case .adapterNotFound: return "OBD adapter not found"
        case .gattDiscoveryFailed(let reason): return "BLE GATT error: \(reason)"
        case .notConnected: return "Not connected to an OBD transport"
        case .commandTimeout(let cmd): return "Timeout waiting for '\(cmd)'"
        case .adapterRejected(let cmd, let reply): return "Adapter rejected '\(cmd)': \(reply)"
        case .noData(let cmd): return "No data for '\(cmd)'"
        case .malformedReply(let cmd, let raw): return "Malformed reply for '\(cmd)': \(raw)"
        case .formulaFailed(let sid, let reason): return "Decode failed for \(sid): \(reason)"
        case .storageFailure(let reason): return "Storage error: \(reason)"
        case .cancelled: return "Operation cancelled"
        }
    }
}

protocol OBDTransport: AnyObject, Sendable {
    var kind: TransportKind { get }
    var adapterName: String { get async }
    var byteEvents: AsyncStream<TransportByteFrame> { get }
    func write(_ data: Data) async throws
    func disconnect() async
}
