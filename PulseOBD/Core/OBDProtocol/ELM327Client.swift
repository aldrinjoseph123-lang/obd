import Foundation

struct ELM327Exchange: Sendable {
    let command: String
    let response: String
    let latencyMs: Double
    let timestamp: Date
}

protocol ELM327ProtocolObserver: AnyObject, Sendable {
    func didReceiveRawFrame(_ frame: TransportByteFrame) async
    func didCompleteExchange(_ exchange: ELM327Exchange) async
    func didEncounterError(_ error: OBDError, command: String?) async
}

/// Serialized ELM327 protocol client decoupled from UI and transport specifics (works identically over BLE, Simulator, or Replay).
/// Uses a lock-free SPSC ring buffer for raw incoming/outgoing frame capture on the hot path.
actor ELM327Client {
    private let transport: any OBDTransport
    private weak var observer: (any ELM327ProtocolObserver)?
    let rawRingBuffer = SPSCRingBuffer<RawOBDFrame>(capacityPowerOfTwo: 4096, defaultValue: RawOBDFrame())
    let criticalEventRing = SPSCRingBuffer<RawOBDFrame>(capacityPowerOfTwo: 256, defaultValue: RawOBDFrame())

    private var readerTask: Task<Void, Never>?
    private var receiveBuffer = ""
    private var pendingContinuation: CheckedContinuation<String, Error>?
    private var activeCommandId: UUID?
    private var timeoutTask: Task<Void, Never>?
    private var currentHeader: String = ""
    private var isInFlight = false
    private var isStoppedManually = false
    private var onUnexpectedDisconnect: (@Sendable () -> Void)?

    private(set) var elmVersion: String = ""
    private(set) var protocolName: String = ""
    private(set) var batteryVoltage: Double?

    init(transport: any OBDTransport, observer: (any ELM327ProtocolObserver)? = nil) {
        self.transport = transport
        self.observer = observer
    }

    func setObserver(_ observer: (any ELM327ProtocolObserver)?) {
        self.observer = observer
    }

    func setOnUnexpectedDisconnect(_ handler: (@Sendable () -> Void)?) {
        self.onUnexpectedDisconnect = handler
    }

    func startListening() {
        guard readerTask == nil else { return }
        isStoppedManually = false
        let stream = transport.byteEvents
        readerTask = Task { [weak self] in
            for await frame in stream {
                guard !Task.isCancelled, let self else { break }
                await self.handleIncomingFrame(frame)
            }
            guard !Task.isCancelled, let self else { return }
            await self.handleStreamClosedUnexpectedly()
        }
    }

    func stop() async {
        isStoppedManually = true
        timeoutTask?.cancel()
        timeoutTask = nil
        activeCommandId = nil
        readerTask?.cancel()
        readerTask = nil
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(throwing: OBDError.cancelled)
        }
        await transport.disconnect()
    }

    func initialize(adaptiveTiming: Bool) async throws -> (firmware: String, protocolName: String, voltage: Double?) {
        startListening()
        let resetReply = try await sendCommand("ATZ", timeoutSeconds: 3.5)
        let fw = resetReply.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.localizedCaseInsensitiveContains("ELM") || !$0.isEmpty } ?? "ELM327"
        elmVersion = fw

        _ = try? await sendCommand("ATE0")
        _ = try? await sendCommand("ATL0")
        _ = try? await sendCommand("ATS0")
        _ = try? await sendCommand("ATH1")
        _ = try? await sendCommand(adaptiveTiming ? "ATAT1" : "ATAT0")
        _ = try? await sendCommand("ATST32")
        _ = try? await sendCommand("ATSP0")
        if let fcReply = try? await sendCommand("ATFCSD300005"), !fcReply.contains("?") {
            _ = try? await sendCommand("ATFCSM1")
        }

        let dpReply = (try? await sendCommand("ATDP")) ?? "AUTO, ISO 15765-4 (CAN 11/500)"
        let proto = dpReply.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        protocolName = proto

        var volts: Double?
        if let rv = try? await sendCommand("ATRV") {
            let digits = rv.filter { $0.isNumber || $0 == "." }
            if let v = Double(digits) {
                volts = v
                batteryVoltage = v
            }
        }
        return (fw, proto, volts)
    }

    func setHeader(_ header: String) async throws {
        let normalized = header.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != currentHeader else { return }
        let reply = try await sendCommand("ATSH\(normalized)")
        if reply.contains("?") || reply.localizedCaseInsensitiveContains("ERROR") {
            await observer?.didEncounterError(.adapterRejected(command: "ATSH\(normalized)", reply: reply), command: "ATSH\(normalized)")
        } else {
            currentHeader = normalized
        }
    }

    func sendCommand(_ command: String, timeoutSeconds: TimeInterval = 2.0) async throws -> String {
        startListening()
        while isInFlight {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        isInFlight = true
        defer { isInFlight = false }

        receiveBuffer = ""
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payload = (trimmed + "\r").data(using: .ascii) else {
            throw OBDError.malformedReply(command: trimmed, raw: "Non-ASCII command")
        }

        let start = Date()
        let outFrame = TransportByteFrame(timestamp: start, direction: .outgoingWrite, payload: payload, note: trimmed)
        rawRingBuffer.push(RawOBDFrame(direction: .outgoingWrite, data: payload), overwriteOldest: true)
        await observer?.didReceiveRawFrame(outFrame)

        let commandId = UUID()
        activeCommandId = commandId

        do {
            let response: String = try await withCheckedThrowingContinuation { cont in
                self.pendingContinuation = cont
                Task {
                    do {
                        try await self.transport.write(payload)
                    } catch {
                        await self.failPending(with: error, commandId: commandId)
                    }
                }
                self.timeoutTask?.cancel()
                self.timeoutTask = Task {
                    try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    await self.timeoutPending(for: trimmed, commandId: commandId)
                }
            }
            let latencyMs = Date().timeIntervalSince(start) * 1000.0
            await observer?.didCompleteExchange(ELM327Exchange(command: trimmed, response: response, latencyMs: latencyMs, timestamp: Date()))
            return response
        } catch let err as OBDError {
            await observer?.didEncounterError(err, command: trimmed)
            throw err
        } catch {
            let wrapped = OBDError.commandTimeout(trimmed)
            await observer?.didEncounterError(wrapped, command: trimmed)
            throw wrapped
        }
    }

    private func handleIncomingFrame(_ frame: TransportByteFrame) async {
        let raw = RawOBDFrame(direction: frame.direction, data: frame.payload)
        if frame.direction == .diagnosticError {
            criticalEventRing.push(raw, overwriteOldest: false)
        } else {
            rawRingBuffer.push(raw, overwriteOldest: true)
        }
        await observer?.didReceiveRawFrame(frame)
        guard frame.direction == .incomingNotify,
              let chunk = String(data: frame.payload, encoding: .ascii) else {
            return
        }
        receiveBuffer.append(chunk)
        if let promptRange = receiveBuffer.range(of: ">") {
            let response = String(receiveBuffer[..<promptRange.lowerBound])
            receiveBuffer = ""
            timeoutTask?.cancel()
            timeoutTask = nil
            activeCommandId = nil
            if let cont = pendingContinuation {
                pendingContinuation = nil
                cont.resume(returning: response)
            }
        }
    }

    private func handleStreamClosedUnexpectedly() async {
        guard !isStoppedManually else { return }
        timeoutTask?.cancel()
        timeoutTask = nil
        activeCommandId = nil
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(throwing: OBDError.notConnected)
        }
        await observer?.didEncounterError(.notConnected, command: "TRANSPORT")
        onUnexpectedDisconnect?()
    }

    private func failPending(with error: Error, commandId: UUID) {
        guard activeCommandId == commandId else { return }
        timeoutTask?.cancel()
        timeoutTask = nil
        activeCommandId = nil
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(throwing: error)
        }
    }

    private func timeoutPending(for command: String, commandId: UUID) {
        guard activeCommandId == commandId else { return }
        timeoutTask = nil
        activeCommandId = nil
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(throwing: OBDError.commandTimeout(command))
        }
    }
}
