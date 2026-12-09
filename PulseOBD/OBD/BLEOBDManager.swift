import Foundation
import CoreBluetooth

struct DiscoveredBLEAdapter: Identifiable, Hashable {
    let id: UUID
    var name: String
    var rssi: Int
    var isLikelyOBD: Bool
    var lastSeen: Date
}

enum ConnectionState: Equatable {
    case disconnected
    case scanning
    case connecting(String)
    case initializing(String)
    case connected(String)
    case demo
    case error(String)

    var isConnectedOrDemo: Bool {
        switch self {
        case .connected, .demo: return true
        default: return false
        }
    }

    var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .scanning: return "Scanning…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .initializing(let name): return "Initializing \(name)…"
        case .connected(let name): return "Connected · \(name)"
        case .demo: return "Demo car · simulated signals"
        case .error(let msg): return "Error: \(msg)"
        }
    }
}

/// Manages CoreBluetooth discovery, GATT serial transport, ELM327 initialization, and ISO-TP CAN frame parsing.
@MainActor
final class BLEOBDManager: NSObject, ObservableObject {
    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var discoveredAdapters: [DiscoveredBLEAdapter] = []
    @Published private(set) var connectionLogs: [String] = []
    @Published private(set) var elmVersion: String = ""
    @Published private(set) var protocolName: String = ""
    @Published private(set) var adapterBatteryVoltage: Double?

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var activePeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?

    private var receiveBuffer = ""
    private var pendingCommandContinuation: CheckedContinuation<String, Error>?
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var currentHeader: String = ""
    private var isCommandInFlight = false

    // Known BLE OBD-II service UUIDs (16-bit & 128-bit)
    private let preferredServiceUUIDs: [CBUUID] = [
        CBUUID(string: "18F0"),                                     // Vgate / vLinker
        CBUUID(string: "FFF0"),                                     // Generic BLE ELM327
        CBUUID(string: "FFE0"),                                     // HM-10 / IOS-Vlink
        CBUUID(string: "AE30"),                                     // Dual-mode BLE serial
        CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455"),     // ISSC Transparent UART
        CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCA9E5")      // Nordic UART
    ]

    private let preferredWriteUUIDs: Set<CBUUID> = [
        CBUUID(string: "2AF1"),
        CBUUID(string: "FFF2"),
        CBUUID(string: "FFE1"),
        CBUUID(string: "FFE2"),
        CBUUID(string: "AE01"),
        CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3"),
        CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCA9E5")
    ]

    private let preferredNotifyUUIDs: Set<CBUUID> = [
        CBUUID(string: "2AF0"),
        CBUUID(string: "FFF1"),
        CBUUID(string: "FFE1"),
        CBUUID(string: "AE02"),
        CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616"),
        CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCA9E5")
    ]

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    func log(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] \(message)"
        connectionLogs.append(line)
        if connectionLogs.count > 250 {
            connectionLogs.removeFirst(connectionLogs.count - 250)
        }
    }

    func clearLogs() {
        connectionLogs.removeAll()
    }

    func startScan() {
        guard bluetoothState == .poweredOn else {
            let reason = bluetoothState == .unauthorized
                ? "Bluetooth permission denied in iOS Settings"
                : "Turn on Bluetooth to scan for BLE OBD adapters"
            connectionState = .error(reason)
            log(reason)
            return
        }
        discoveredAdapters.removeAll()
        peripheralsById.removeAll()
        connectionState = .scanning
        log("Scanning for BLE OBD adapters (OBDII, IOS-Vlink, vLinker)…")
        centralManager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        centralManager.stopScan()
        if case .scanning = connectionState {
            connectionState = .disconnected
        }
    }

    func startDemoMode() {
        disconnect()
        elmVersion = "ELM327 v1.5 (PulseOBD demo)"
        protocolName = "Simulated ELM327 on ISO 15765-4 CAN 11/500"
        adapterBatteryVoltage = 14.3
        connectionState = .demo
        log("Started simulated Elantra N demo mode")
    }

    func disconnect() {
        centralManager.stopScan()
        timeoutTask?.cancel()
        timeoutTask = nil
        if let peripheral = activePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        activePeripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        receiveBuffer = ""
        currentHeader = ""
        isCommandInFlight = false
        pendingCommandContinuation?.resume(throwing: CancellationError())
        pendingCommandContinuation = nil
        connectContinuation?.resume(throwing: CancellationError())
        connectContinuation = nil
        connectionState = .disconnected
        log("Disconnected")
    }

    func connect(to adapter: DiscoveredBLEAdapter, adaptiveTiming: Bool) async throws {
        guard let peripheral = peripheralsById[adapter.id] else {
            throw NSError(domain: "PulseOBD", code: -1, userInfo: [NSLocalizedDescriptionKey: "Adapter not found"])
        }
        centralManager.stopScan()
        activePeripheral = peripheral
        peripheral.delegate = self
        receiveBuffer = ""
        currentHeader = ""
        connectionState = .connecting(adapter.name)
        log("Connecting to \(adapter.name)…")

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            self.connectContinuation = cont
            self.centralManager.connect(peripheral, options: nil)
        }

        connectionState = .initializing(adapter.name)
        try await initializeELM327(adaptiveTiming: adaptiveTiming)
        connectionState = .connected(adapter.name)
        log("Connected and ready on \(adapter.name) (\(protocolName))")
    }

    private func initializeELM327(adaptiveTiming: Bool) async throws {
        let resetReply = try await sendCommand("ATZ", timeoutSeconds: 3.5)
        elmVersion = resetReply.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.localizedCaseInsensitiveContains("ELM") || !$0.isEmpty } ?? "ELM327"
        log("Adapter: \(elmVersion)")

        _ = try? await sendCommand("ATE0")
        _ = try? await sendCommand("ATL0")
        _ = try? await sendCommand("ATS0")
        _ = try? await sendCommand("ATH1")
        _ = try? await sendCommand(adaptiveTiming ? "ATAT1" : "ATAT0")
        _ = try? await sendCommand("ATST32")
        _ = try? await sendCommand("ATSP0")
        if let fcReply = try? await sendCommand("ATFCSD300005"), !fcReply.contains("?") {
            _ = try? await sendCommand("ATFCSM1")
            log("Long replies paced: 5 ms between frames")
        }

        let dpReply = (try? await sendCommand("ATDP")) ?? "AUTO, ISO 15765-4 (CAN 11/500)"
        protocolName = dpReply.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        if let rv = try? await sendCommand("ATRV") {
            let digits = rv.filter { $0.isNumber || $0 == "." }
            if let v = Double(digits) { adapterBatteryVoltage = v }
        }
    }

    func setHeader(_ header: String) async throws {
        let normalized = header.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != currentHeader else { return }
        let reply = try await sendCommand("ATSH\(normalized)")
        if reply.contains("?") || reply.localizedCaseInsensitiveContains("ERROR") {
            log("Adapter didn't confirm header \(normalized)")
        } else {
            currentHeader = normalized
        }
    }

    func sendCommand(_ command: String, timeoutSeconds: TimeInterval = 2.0) async throws -> String {
        guard let peripheral = activePeripheral,
              let writeChar = writeCharacteristic else {
            throw NSError(domain: "PulseOBD", code: -2, userInfo: [NSLocalizedDescriptionKey: "Not connected to BLE adapter"])
        }
        while isCommandInFlight {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        isCommandInFlight = true
        defer { isCommandInFlight = false }

        receiveBuffer = ""
        let payloadString = command.trimmingCharacters(in: .whitespacesAndNewlines) + "\r"
        guard let payload = payloadString.data(using: .ascii) else {
            throw NSError(domain: "PulseOBD", code: -3, userInfo: [NSLocalizedDescriptionKey: "Invalid ASCII command"])
        }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            self.pendingCommandContinuation = cont
            self.timeoutTask?.cancel()
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                if let pending = self.pendingCommandContinuation {
                    self.pendingCommandContinuation = nil
                    pending.resume(throwing: NSError(domain: "PulseOBD", code: -4, userInfo: [NSLocalizedDescriptionKey: "Timeout on '\(command)'"]))
                }
            }

            let writeType: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            let maxLen = max(20, peripheral.maximumWriteValueLength(for: writeType))
            var offset = 0
            while offset < payload.count {
                let end = min(offset + maxLen, payload.count)
                let chunk = payload.subdata(in: offset..<end)
                peripheral.writeValue(chunk, for: writeChar, type: writeType)
                offset = end
            }
        }
    }

    // MARK: - OBD Response Parsing (with ATH1 CAN headers & ISO-TP reassembly)

    /// Extracts payload bytes for a single-PID or Mode 22 reply (e.g. `41 0C 1A F8` -> `[0x1A, 0xF8]`, or multi-frame `62 E0 01 ...`).
    static func parseSingleCommandBytes(rawReply: String, command: String) -> [UInt8]? {
        let cleaned = rawReply.uppercased()
        if cleaned.contains("NO DATA") || cleaned.contains("ERROR") || cleaned.contains("UNABLE TO CONNECT") || cleaned.contains("?") {
            return nil
        }

        let cmdClean = command.uppercased().replacingOccurrences(of: " ", with: "")
        guard cmdClean.count >= 4,
              let modeByte = UInt8(cmdClean.prefix(2), radix: 16) else {
            return nil
        }
        let expectedResponseService = modeByte + 0x40
        let expectedPrefixHex = String(format: "%02X", expectedResponseService) + cmdClean.dropFirst(2)

        let framesByHeader = assembleCANFrames(from: cleaned)
        for (_, assembledBytes) in framesByHeader {
            let hex = assembledBytes.map { String(format: "%02X", $0) }.joined()
            if let range = hex.range(of: expectedPrefixHex) {
                let tailHex = String(hex[range.upperBound...])
                return hexToBytes(tailHex)
            }
        }
        return nil
    }

    /// Parses a batched Mode 01 CAN reply (`010C0D05...`) into a dictionary of `[PID byte: data bytes]`.
    static func parseBatchedMode01Reply(rawReply: String, requestedPIDs: [UInt8]) -> [UInt8: [UInt8]] {
        let cleaned = rawReply.uppercased()
        if cleaned.contains("NO DATA") || cleaned.contains("ERROR") || cleaned.contains("?") {
            return [:]
        }
        let framesByHeader = assembleCANFrames(from: cleaned)
        var result: [UInt8: [UInt8]] = [:]

        for (_, bytes) in framesByHeader {
            guard let startIdx = bytes.firstIndex(of: 0x41) else { continue }
            var idx = startIdx + 1
            while idx < bytes.count {
                let pid = bytes[idx]
                idx += 1
                let expectedLen = mode01ByteLength(for: pid)
                guard idx + expectedLen <= bytes.count else { break }
                if requestedPIDs.contains(pid) {
                    result[pid] = Array(bytes[idx..<(idx + expectedLen)])
                }
                idx += expectedLen
            }
        }
        return result
    }

    static func parseDTCs(rawReply: String, isPending: Bool) -> [DiagnosticTroubleCode] {
        let cleaned = rawReply.uppercased()
        if cleaned.contains("NO DATA") || cleaned.contains("?") { return [] }
        let expectedMode: UInt8 = isPending ? 0x47 : 0x43
        var codes: [DiagnosticTroubleCode] = []

        for (_, bytes) in assembleCANFrames(from: cleaned) {
            guard let startIdx = bytes.firstIndex(of: expectedMode) else { continue }
            var i = startIdx + 1
            // Some CAN frames include a DTC count byte right after 0x43/0x47 if remaining length is odd
            if (bytes.count - i) % 2 == 1 { i += 1 }
            while i + 1 < bytes.count {
                let b1 = bytes[i]
                let b2 = bytes[i + 1]
                i += 2
                if b1 == 0 && b2 == 0 { continue }
                let prefixMap = ["P", "C", "B", "U"]
                let prefix = prefixMap[Int((b1 >> 6) & 0x03)]
                let d1 = (b1 >> 4) & 0x03
                let d2 = b1 & 0x0F
                let d3 = (b2 >> 4) & 0x0F
                let d4 = b2 & 0x0F
                let code = String(format: "%@%X%X%X%X", prefix, d1, d2, d3, d4)
                codes.append(DiagnosticTroubleCode(code: code, isPending: isPending, description: isPending ? "Pending trouble code" : "Confirmed trouble code"))
            }
        }
        return Array(Set(codes)).sorted { $0.code < $1.code }
    }

    /// Reassembles single-frame and ISO-TP multi-frame CAN lines (with 3-char 11-bit header like `7E8...` or headerless).
    private static func assembleCANFrames(from raw: String) -> [String: [UInt8]] {
        let lines = raw.components(separatedBy: CharacterSet.newlines)
            .map { $0.replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != ">" && !$0.hasPrefix("SEARCHING") && !$0.hasPrefix("STOPPED") }

        var byHeader: [String: [UInt8]] = [:]
        var multiFrameExpectedLen: [String: Int] = [:]

        for line in lines {
            // Check 11-bit CAN header (3 hex chars, e.g., 7E8, 7E9) + data
            let header: String
            let dataHex: String
            if line.count >= 5, line.hasPrefix("7"), isHex(String(line.prefix(3))) {
                header = String(line.prefix(3))
                dataHex = String(line.dropFirst(3))
            } else {
                header = "RAW"
                dataHex = line
            }

            let rawBytes = hexToBytes(dataHex)
            guard !rawBytes.isEmpty else { continue }

            // Headerless or already stripped response
            if header == "RAW" {
                byHeader[header, default: []].append(contentsOf: rawBytes)
                continue
            }

            let pci = rawBytes[0]
            let frameType = pci & 0xF0
            if frameType == 0x00 {
                // Single frame: lower nibble is length
                let len = Int(pci & 0x0F)
                let sliceEnd = min(1 + len, rawBytes.count)
                if sliceEnd > 1 {
                    byHeader[header] = Array(rawBytes[1..<sliceEnd])
                }
            } else if frameType == 0x10 && rawBytes.count >= 2 {
                // First frame: 12-bit length
                let totalLen = (Int(pci & 0x0F) << 8) | Int(rawBytes[1])
                multiFrameExpectedLen[header] = totalLen
                byHeader[header] = Array(rawBytes.dropFirst(2))
            } else if frameType == 0x20 {
                // Consecutive frame
                byHeader[header, default: []].append(contentsOf: rawBytes.dropFirst(1))
                if let expected = multiFrameExpectedLen[header], let cur = byHeader[header], cur.count > expected {
                    byHeader[header] = Array(cur.prefix(expected))
                }
            } else {
                byHeader[header, default: []].append(contentsOf: rawBytes)
            }
        }
        return byHeader
    }

    private static func mode01ByteLength(for pid: UInt8) -> Int {
        switch pid {
        case 0x00, 0x01, 0x02, 0x13, 0x1C, 0x1D, 0x20, 0x24, 0x34, 0x40, 0x41, 0x60, 0x80:
            return 4
        case 0x03, 0x0A, 0x0C, 0x10, 0x14...0x1B, 0x1F, 0x21, 0x22, 0x23, 0x31, 0x32, 0x3C...0x3F, 0x42, 0x43, 0x44, 0x4D, 0x4E, 0x5E, 0x63:
            return 2
        default:
            return 1
        }
    }

    private static func isHex(_ str: String) -> Bool {
        !str.isEmpty && str.allSatisfy { $0.isHexDigit }
    }

    private static func hexToBytes(_ hex: String) -> [UInt8] {
        let chars = Array(hex)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            let pair = String([chars[i], chars[i + 1]])
            if let b = UInt8(pair, radix: 16) {
                bytes.append(b)
            }
            i += 2
        }
        return bytes
    }
}

extension BLEOBDManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.bluetoothState = central.state
            self.log("Bluetooth state: \(central.state.rawValue)")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Unknown BLE Device"
        let upper = name.uppercased()
        let obdKeywords = ["OBD", "VLINK", "V-LINK", "VGATE", "VEEPEAK", "ELM", "CARISTA", "IOS-", "OBDLINK", "TONWON", "KONNWEI", "FIXD"]
        let likelyOBD = obdKeywords.contains { upper.contains($0) }

        Task { @MainActor in
            self.peripheralsById[peripheral.identifier] = peripheral
            let item = DiscoveredBLEAdapter(
                id: peripheral.identifier,
                name: name,
                rssi: RSSI.intValue,
                isLikelyOBD: likelyOBD,
                lastSeen: Date()
            )
            if let idx = self.discoveredAdapters.firstIndex(where: { $0.id == item.id }) {
                self.discoveredAdapters[idx] = item
            } else {
                self.discoveredAdapters.append(item)
            }
            self.discoveredAdapters.sort {
                if $0.isLikelyOBD != $1.isLikelyOBD { return $0.isLikelyOBD }
                return $0.rssi > $1.rssi
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.log("GATT connected, discovering services…")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            let msg = error?.localizedDescription ?? "Could not connect to the adapter"
            self.connectionState = .error(msg)
            self.connectContinuation?.resume(throwing: NSError(domain: "PulseOBD", code: -5, userInfo: [NSLocalizedDescriptionKey: msg]))
            self.connectContinuation = nil
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            let reason = error?.localizedDescription ?? "Connection lost"
            self.log("Disconnected: \(reason)")
            self.activePeripheral = nil
            self.writeCharacteristic = nil
            self.notifyCharacteristic = nil
            if self.connectionState.isConnectedOrDemo {
                self.connectionState = .disconnected
            }
            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume(throwing: NSError(domain: "PulseOBD", code: -7, userInfo: [NSLocalizedDescriptionKey: reason]))
            }
        }
    }
}

extension BLEOBDManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            if let error {
                self.connectContinuation?.resume(throwing: error)
                self.connectContinuation = nil
                return
            }
            guard let services = peripheral.services, !services.isEmpty else {
                self.connectContinuation?.resume(throwing: NSError(domain: "PulseOBD", code: -6, userInfo: [NSLocalizedDescriptionKey: "No GATT services found"]))
                self.connectContinuation = nil
                return
            }
            for service in services {
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil, let chars = service.characteristics else { return }

            let isPreferredService = self.preferredServiceUUIDs.contains(service.uuid)
            for c in chars {
                let canNotify = c.properties.contains(.notify) || c.properties.contains(.indicate)
                let canWrite = c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse)

                if canNotify && (self.notifyCharacteristic == nil || self.preferredNotifyUUIDs.contains(c.uuid) || isPreferredService) {
                    self.notifyCharacteristic = c
                }
                if canWrite && (self.writeCharacteristic == nil || self.preferredWriteUUIDs.contains(c.uuid) || isPreferredService) {
                    self.writeCharacteristic = c
                }
            }

            if let notifyChar = self.notifyCharacteristic, self.writeCharacteristic != nil, self.connectContinuation != nil {
                peripheral.setNotifyValue(true, for: notifyChar)
                self.log("Serial GATT ready (\(service.uuid.uuidString))")
                self.connectContinuation?.resume()
                self.connectContinuation = nil
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, let chunk = String(data: data, encoding: .ascii) else { return }
        Task { @MainActor in
            self.receiveBuffer.append(chunk)
            if let promptRange = self.receiveBuffer.range(of: ">") {
                let response = String(self.receiveBuffer[..<promptRange.lowerBound])
                self.receiveBuffer = ""
                self.timeoutTask?.cancel()
                self.timeoutTask = nil
                if let pending = self.pendingCommandContinuation {
                    self.pendingCommandContinuation = nil
                    pending.resume(returning: response)
                }
            }
        }
    }
}
