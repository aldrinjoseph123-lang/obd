import Foundation

/// Synthetic ELM327 + Hyundai Elantra N ECU transport implementing `OBDTransport`
/// so Simulator mode exercises the exact same protocol parser, formula engine, and trip recorder as live BLE.
actor SimulatorTransport: OBDTransport {
    let kind: TransportKind = .simulator
    var adapterName: String { "PulseOBD Elantra N Simulator" }

    private var streamContinuation: AsyncStream<TransportByteFrame>.Continuation?
    private var currentHeader: String = "7DF"
    private var step: Double = 0
    private var injectMalformedCounter: Int = 0

    nonisolated let byteEvents: AsyncStream<TransportByteFrame>

    init() {
        var captured: AsyncStream<TransportByteFrame>.Continuation?
        self.byteEvents = AsyncStream { cont in
            captured = cont
        }
        self.streamContinuation = captured
    }

    func write(_ data: Data) async throws {
        guard let cmdRaw = String(data: data, encoding: .ascii) else { return }
        let cmd = cmdRaw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        step += 0.14
        injectMalformedCounter += 1

        // Tiny realistic ELM327 latency (12ms)
        try? await Task.sleep(nanoseconds: 12_000_000)

        let reply = buildELM327Reply(for: cmd)
        if let replyData = (reply + "\r>").data(using: .ascii) {
            // Deliver in BLE-like 20-byte chunks to exercise chunk reassembly too
            var offset = 0
            while offset < replyData.count {
                let end = min(offset + 20, replyData.count)
                let chunk = replyData.subdata(in: offset..<end)
                streamContinuation?.yield(TransportByteFrame(direction: .incomingNotify, payload: chunk, note: "sim"))
                offset = end
            }
        }
    }

    func disconnect() async {
        streamContinuation?.yield(TransportByteFrame(direction: .connectionEvent, payload: Data("Simulator stopped".utf8), note: "stop"))
        streamContinuation?.finish()
    }

    private func buildELM327Reply(for cmd: String) -> String {
        if cmd == "ATZ" { return "ELM327 v1.5 (PulseOBD Simulator)" }
        if cmd == "ATI" { return "ELM327 v1.5" }
        if cmd == "STI" { return "STN2120 v5.6.5" }
        if cmd == "STSL" { return "OK" }
        if cmd.hasPrefix("ATE") || cmd.hasPrefix("ATL") || cmd.hasPrefix("ATS") || cmd.hasPrefix("ATH") ||
            cmd.hasPrefix("ATAT") || cmd.hasPrefix("ATST") || cmd.hasPrefix("ATSP") || cmd.hasPrefix("ATFC") ||
            cmd == "ATAL" || cmd == "ATCFC1" {
            return "OK"
        }
        if cmd == "ATDP" { return "AUTO, ISO 15765-4 (CAN 11/500)" }
        if cmd == "ATRV" { return "14.3V" }
        if cmd.hasPrefix("ATSH") {
            currentHeader = String(cmd.dropFirst(4))
            return "OK"
        }
        if cmd == "0902" {
            // Mode 09 PID 02: 49 02 01 + 17-char ASCII VIN ("KMHLN4DG7RU000001")
            var bytes: [UInt8] = [0x49, 0x02, 0x01]
            bytes.append(contentsOf: Array("KMHLN4DG7RU000001".utf8))
            return formatISOTP(header: "7E8", bytes: bytes)
        }
        if cmd == "0904" {
            var bytes: [UInt8] = [0x49, 0x04, 0x01]
            bytes.append(contentsOf: Array("CN7N20T001".utf8))
            return formatISOTP(header: "7E8", bytes: bytes)
        }
        if cmd == "03" { return "7E8 02 43 00" }
        if cmd == "07" { return "7E8 02 47 00" }
        if cmd == "04" { return "7E8 01 44" }

        // Supported PID bitmasks
        if cmd == "0100" { return "7E8 06 41 00 BE 3F A8 13" }
        if cmd == "0120" { return "7E8 06 41 20 80 01 B8 01" }
        if cmd == "0140" { return "7E8 06 41 40 7A DC 80 01" }
        if cmd == "0160" { return "7E8 06 41 60 E0 00 00 00" }

        let pull = max(0, sin(step * 0.45))
        let rpmVal = Int((850 + pull * 5950 + sin(step * 3.1) * 140) * 4)
        let speedVal = Int(min(220, max(0, pull * 138 + sin(step * 0.3) * 12)))
        let coolantVal = Int(90 + pull * 4 + 40)
        let boostKpa = -45.0 + pull * 195.0
        let mapVal = Int(min(255, max(20, 101.3 + boostKpa)))
        let baroVal = 101
        let throttleVal = Int(min(255, max(10, pull * 245)))
        let iatVal = Int(32 + pull * 11 + 40)
        let timingVal = Int((18 - pull * 10 + 64) * 2)
        let voltMv = 14300
        let fuelPct = Int(68 * 255 / 100)
        let stftVal = Int((sin(step) * 2.4 + 100) * 128 / 100)
        let ltftVal = Int((-0.8 + 100) * 128 / 100)
        let lambdaRaw = Int((pull > 0.6 ? 0.81 : 1.00) * 32768)

        // Mode 01 batched or single
        if cmd.hasPrefix("01") {
            let pidHex = String(cmd.dropFirst(2))
            var payload: [UInt8] = [0x41]
            var idx = pidHex.startIndex
            while pidHex.distance(from: idx, to: pidHex.endIndex) >= 2 {
                let next = pidHex.index(idx, offsetBy: 2)
                let p = UInt8(pidHex[idx..<next], radix: 16) ?? 0
                payload.append(p)
                switch p {
                case 0x0C: payload.append(contentsOf: [UInt8((rpmVal >> 8) & 0xFF), UInt8(rpmVal & 0xFF)])
                case 0x0D: payload.append(UInt8(speedVal & 0xFF))
                case 0x05: payload.append(UInt8(coolantVal & 0xFF))
                case 0x0B: payload.append(UInt8(mapVal & 0xFF))
                case 0x33: payload.append(UInt8(baroVal & 0xFF))
                case 0x11, 0x49: payload.append(UInt8(throttleVal & 0xFF))
                case 0x0F: payload.append(UInt8(iatVal & 0xFF))
                case 0x0E: payload.append(UInt8(timingVal & 0xFF))
                case 0x42: payload.append(contentsOf: [UInt8((voltMv >> 8) & 0xFF), UInt8(voltMv & 0xFF)])
                case 0x2F: payload.append(UInt8(fuelPct & 0xFF))
                case 0x06: payload.append(UInt8(stftVal & 0xFF))
                case 0x07: payload.append(UInt8(ltftVal & 0xFF))
                case 0x34, 0x44: payload.append(contentsOf: [UInt8((lambdaRaw >> 8) & 0xFF), UInt8(lambdaRaw & 0xFF)])
                case 0x04: payload.append(UInt8(min(255, Int((18 + pull * 78) * 2.55))))
                case 0x10:
                    let maf = Int((4.5 + pull * 185) * 100)
                    payload.append(contentsOf: [UInt8((maf >> 8) & 0xFF), UInt8(maf & 0xFF)])
                default:
                    let len = CANFrameParser.mode01ByteLength(for: p)
                    payload.append(contentsOf: Array(repeating: 0x32, count: len))
                }
                idx = next
            }
            return formatISOTP(header: "7E8", bytes: payload)
        }

        // Hyundai Elantra N Mode 22 responses
        if cmd == "22E001" {
            // Bytes after 62 E0 01: G(idx 6)=oil+40, H/I(idx 7,8)=turbo boost / 0.008291
            var bytes = Array(repeating: UInt8(0x20), count: 16)
            bytes[0] = 0x62; bytes[1] = 0xE0; bytes[2] = 0x01
            let oilC = Int(92 + pull * 9)
            bytes[3 + 6] = UInt8(oilC + 40)
            let tpRaw = max(0, Int((boostKpa) / 0.008291))
            bytes[3 + 7] = UInt8((tpRaw >> 8) & 0xFF)
            bytes[3 + 8] = UInt8(tpRaw & 0xFF)
            return formatISOTP(header: "7E8", bytes: bytes)
        }

        if cmd == "22E00A" {
            // AZ(51)/BA(52) = wastegate / 0.00305176
            var bytes = Array(repeating: UInt8(0x00), count: 58)
            bytes[0] = 0x62; bytes[1] = 0xE0; bytes[2] = 0x0A
            let wgp = min(100, max(12, 88 - pull * 58))
            let raw = Int(wgp / 0.00305176)
            bytes[3 + 51] = UInt8((raw >> 8) & 0xFF)
            bytes[3 + 52] = UInt8(raw & 0xFF)
            return formatISOTP(header: "7E8", bytes: bytes)
        }

        if cmd == "22E021" {
            // BB(53)/BC(54) = signed16 knock retard
            var bytes = Array(repeating: UInt8(0x00), count: 60)
            bytes[0] = 0x62; bytes[1] = 0xE0; bytes[2] = 0x21
            let kr = pull > 0.85 ? -1.1 : 0.0
            let raw = Int16((kr / 0.00610352).rounded())
            let u = UInt16(bitPattern: raw)
            bytes[3 + 53] = UInt8((u >> 8) & 0xFF)
            bytes[3 + 54] = UInt8(u & 0xFF)
            return formatISOTP(header: "7E8", bytes: bytes)
        }

        if cmd == "2201A4" {
            // AA(26)=gear, AH(33)=dct1, AI(34)=dct2
            var bytes = Array(repeating: UInt8(0x00), count: 40)
            bytes[0] = 0x62; bytes[1] = 0x01; bytes[2] = 0xA4
            let gear = UInt8(min(8, max(1, Int(1 + pull * 6.5))))
            let dct1 = UInt8((78.0 + pull * 16.0 + 48.0) / 0.75)
            let dct2 = UInt8((76.0 + pull * 14.0 + 48.0) / 0.75)
            bytes[3 + 26] = gear
            bytes[3 + 33] = dct1
            bytes[3 + 34] = dct2
            return formatISOTP(header: "7E9", bytes: bytes)
        }

        return "NO DATA"
    }

    private func formatISOTP(header: String, bytes: [UInt8]) -> String {
        if bytes.count <= 7 {
            let pci = String(format: "%02X", bytes.count)
            let dataHex = bytes.map { String(format: "%02X", $0) }.joined()
            return "\(header)\(pci)\(dataHex)"
        }
        var lines: [String] = []
        let totalLen = bytes.count
        let firstPci = String(format: "%02X%02X", 0x10 | ((totalLen >> 8) & 0x0F), totalLen & 0xFF)
        let firstChunk = bytes.prefix(6).map { String(format: "%02X", $0) }.joined()
        lines.append("\(header)\(firstPci)\(firstChunk)")

        var offset = 6
        var seq = 1
        while offset < bytes.count {
            let end = min(offset + 7, bytes.count)
            let pci = String(format: "%02X", 0x20 | (seq & 0x0F))
            let chunk = bytes[offset..<end].map { String(format: "%02X", $0) }.joined()
            lines.append("\(header)\(pci)\(chunk)")
            offset = end
            seq += 1
        }
        return lines.joined(separator: "\r")
    }
}
