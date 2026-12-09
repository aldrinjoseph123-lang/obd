import Foundation

struct DiagnosticTroubleCode: Identifiable, Hashable, Codable, Sendable {
    var id: String { "\(isPending ? "P" : "C")-\(code)" }
    let code: String
    let isPending: Bool
    let description: String
}

/// Pure, deterministic CAN / ISO-TP / ELM327 response parser shared identically by live BLE, simulator, and offline replay.
enum CANFrameParser {
    /// Extracts payload bytes for a single OBD command reply (e.g., `010C` -> `41 0C ...`, `22E001` -> `62 E0 01 ...`).
    static func parseSingleCommandBytes(rawReply: String, command: String) throws -> [UInt8] {
        let cleaned = rawReply.uppercased()
        if cleaned.contains("NO DATA") {
            throw OBDError.noData(command: command)
        }
        if cleaned.contains("UNABLE TO CONNECT") || cleaned.contains("BUS INIT") || cleaned.contains("CAN ERROR") || cleaned.contains("STOPPED") || cleaned.contains("?") {
            throw OBDError.adapterRejected(command: command, reply: rawReply.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let cmdClean = command.uppercased().replacingOccurrences(of: " ", with: "")
        guard cmdClean.count >= 4,
              let modeByte = UInt8(cmdClean.prefix(2), radix: 16) else {
            throw OBDError.malformedReply(command: command, raw: rawReply)
        }
        let expectedResponseService = modeByte + 0x40
        let expectedPrefixHex = String(format: "%02X", expectedResponseService) + cmdClean.dropFirst(2)

        let framesByHeader = assembleCANFrames(from: cleaned)
        for (_, assembledBytes) in framesByHeader {
            let hex = assembledBytes.map { String(format: "%02X", $0) }.joined()
            if let range = hex.range(of: expectedPrefixHex) {
                let tailHex = String(hex[range.upperBound...])
                let bytes = hexToBytes(tailHex)
                if !bytes.isEmpty {
                    return bytes
                }
            }
        }
        throw OBDError.malformedReply(command: command, raw: rawReply.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Parses a batched Mode 01 CAN reply (`010C0D05...`) into `[PID byte: data bytes]`.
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
                codes.append(
                    DiagnosticTroubleCode(
                        code: code,
                        isPending: isPending,
                        description: isPending ? "Pending trouble code" : "Confirmed trouble code"
                    )
                )
            }
        }
        return Array(Set(codes)).sorted { $0.code < $1.code }
    }

    /// Reassembles single-frame (`0x0N`) and ISO-TP multi-frame (`0x10..0x2F`) CAN lines.
    static func assembleCANFrames(from raw: String) -> [String: [UInt8]] {
        let lines = raw.components(separatedBy: CharacterSet.newlines)
            .map { $0.replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != ">" && !$0.hasPrefix("SEARCHING") && !$0.hasPrefix("STOPPED") }

        var byHeader: [String: [UInt8]] = [:]
        var multiFrameExpectedLen: [String: Int] = [:]

        for line in lines {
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

            if header == "RAW" {
                byHeader[header, default: []].append(contentsOf: rawBytes)
                continue
            }

            let pci = rawBytes[0]
            let frameType = pci & 0xF0
            if frameType == 0x00 {
                let len = Int(pci & 0x0F)
                let sliceEnd = min(1 + len, rawBytes.count)
                if sliceEnd > 1 {
                    byHeader[header] = Array(rawBytes[1..<sliceEnd])
                }
            } else if frameType == 0x10 && rawBytes.count >= 2 {
                let totalLen = (Int(pci & 0x0F) << 8) | Int(rawBytes[1])
                multiFrameExpectedLen[header] = totalLen
                byHeader[header] = Array(rawBytes.dropFirst(2))
            } else if frameType == 0x20 {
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

    static func mode01ByteLength(for pid: UInt8) -> Int {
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
