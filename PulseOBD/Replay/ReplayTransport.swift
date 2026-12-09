import Foundation

/// Replays recorded incoming bytes from a saved trip over the exact same `OBDTransport` interface used by Live BLE.
actor ReplayTransport: OBDTransport {
    let kind: TransportKind = .replay
    private let name: String
    private let exchanges: [StoredProtocolExchange]
    private var cursor: Int = 0
    private var continuation: AsyncStream<TransportByteFrame>.Continuation?

    nonisolated let byteEvents: AsyncStream<TransportByteFrame>

    var adapterName: String { name }

    init(tripId: String, exchanges: [StoredProtocolExchange]) {
        self.name = "Replay (\(tripId))"
        self.exchanges = exchanges
        var captured: AsyncStream<TransportByteFrame>.Continuation?
        self.byteEvents = AsyncStream { cont in
            captured = cont
        }
        self.continuation = captured
    }

    func write(_ data: Data) async throws {
        guard let cmdRaw = String(data: data, encoding: .ascii) else { return }
        let cmd = cmdRaw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let matched: StoredProtocolExchange?
        if cursor < exchanges.count && exchanges[cursor].command.uppercased() == cmd {
            matched = exchanges[cursor]
            cursor += 1
        } else if let foundIdx = exchanges.indices.first(where: { $0 >= cursor && exchanges[$0].command.uppercased() == cmd }) {
            matched = exchanges[foundIdx]
            cursor = foundIdx + 1
        } else {
            matched = exchanges.first(where: { $0.command.uppercased() == cmd })
        }

        let replyText = (matched?.response ?? "NO DATA") + "\r>"
        if let bytes = replyText.data(using: .ascii) {
            continuation?.yield(TransportByteFrame(direction: .incomingNotify, payload: bytes, note: "replay:\(cmd)"))
        }
    }

    func disconnect() async {
        continuation?.finish()
    }
}
