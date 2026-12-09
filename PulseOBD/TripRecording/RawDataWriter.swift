import Foundation

struct CapturedRawFrame: Identifiable, Equatable, Sendable {
    let id: Int
    let timestamp: Date
    let direction: TransportDirection
    let note: String
    let payload: Data
}

/// Append-only framed binary logger (`raw_capture.bin`) preserving original BLE/transport bytes without hex inflation.
/// Format:
/// File Header: "POBD" (4 bytes) + version UInt32 LE (4 bytes)
/// Record: [tsMs: Int64 LE][direction: UInt8][noteLen: UInt16 LE][payloadLen: UInt32 LE][noteUTF8][payload]
actor RawDataWriter {
    static let magic: [UInt8] = [0x50, 0x4F, 0x42, 0x44] // "POBD"
    static let formatVersion: UInt32 = 1

    private let fileURL: URL
    private var handle: FileHandle?
    private var pendingBuffer = Data()
    private(set) var frameCount: Int = 0
    private(set) var totalBytesWritten: Int64 = 0

    init(fileURL: URL) throws {
        self.fileURL = fileURL
        let fm = FileManager.default
        if !fm.fileExists(atPath: fileURL.path) {
            var header = Data(Self.magic)
            var ver = Self.formatVersion.littleEndian
            header.append(Data(bytes: &ver, count: 4))
            fm.createFile(
                atPath: fileURL.path,
                contents: header,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
            totalBytesWritten = Int64(header.count)
        } else {
            let attrs = try fm.attributesOfItem(atPath: fileURL.path)
            totalBytesWritten = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        }
        let fh = try FileHandle(forUpdating: fileURL)
        try fh.seekToEnd()
        self.handle = fh
    }

    func append(_ frame: TransportByteFrame) throws {
        let noteData = (frame.note ?? "").data(using: .utf8) ?? Data()
        let noteLen = UInt16(min(noteData.count, Int(UInt16.max)))
        let payloadLen = UInt32(frame.payload.count)
        let tsMs = Int64(frame.timestamp.timeIntervalSince1970 * 1000.0)

        var tsLE = tsMs.littleEndian
        var dir = frame.direction.rawValue
        var nLenLE = noteLen.littleEndian
        var pLenLE = payloadLen.littleEndian

        pendingBuffer.append(Data(bytes: &tsLE, count: 8))
        pendingBuffer.append(Data(bytes: &dir, count: 1))
        pendingBuffer.append(Data(bytes: &nLenLE, count: 2))
        pendingBuffer.append(Data(bytes: &pLenLE, count: 4))
        pendingBuffer.append(noteData.prefix(Int(noteLen)))
        pendingBuffer.append(frame.payload)

        frameCount += 1
        if pendingBuffer.count >= 4096 || frame.direction != .incomingNotify {
            try flush()
        }
    }

    func flush() throws {
        guard !pendingBuffer.isEmpty, let handle else { return }
        try handle.write(contentsOf: pendingBuffer)
        totalBytesWritten += Int64(pendingBuffer.count)
        pendingBuffer.removeAll(keepingCapacity: true)
    }

    func close() throws {
        try flush()
        try handle?.synchronize()
        try handle?.close()
        handle = nil
    }
}

enum RawCaptureReader {
    static func readAllFrames(from fileURL: URL) throws -> [CapturedRawFrame] {
        let data = try Data(contentsOf: fileURL)
        guard data.count >= 8, Array(data.prefix(4)) == RawDataWriter.magic else {
            throw OBDError.storageFailure("Invalid raw_capture.bin header")
        }

        var frames: [CapturedRawFrame] = []
        var offset = 8
        var idx = 0

        while offset + 15 <= data.count {
            let tsMs = data.readInt64LE(at: offset)
            let dirRaw = data[offset + 8]
            let noteLen = Int(data.readUInt16LE(at: offset + 9))
            let payloadLen = Int(data.readUInt32LE(at: offset + 11))
            offset += 15

            guard offset + noteLen + payloadLen <= data.count else {
                // Truncated tail after crash/termination — stop cleanly preserving all valid prior frames
                break
            }
            let noteData = data.subdata(in: offset..<(offset + noteLen))
            offset += noteLen
            let payload = data.subdata(in: offset..<(offset + payloadLen))
            offset += payloadLen

            let dir = TransportDirection(rawValue: dirRaw) ?? .incomingNotify
            let note = String(data: noteData, encoding: .utf8) ?? ""
            frames.append(
                CapturedRawFrame(
                    id: idx,
                    timestamp: Date(timeIntervalSince1970: Double(tsMs) / 1000.0),
                    direction: dir,
                    note: note,
                    payload: payload
                )
            )
            idx += 1
        }
        return frames
    }
}

private extension Data {
    func readInt64LE(at offset: Int) -> Int64 {
        var val: Int64 = 0
        _ = Swift.withUnsafeMutableBytes(of: &val) { copyBytes(to: $0, from: offset..<(offset + 8)) }
        return Int64(littleEndian: val)
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        var val: UInt16 = 0
        _ = Swift.withUnsafeMutableBytes(of: &val) { copyBytes(to: $0, from: offset..<(offset + 2)) }
        return UInt16(littleEndian: val)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        var val: UInt32 = 0
        _ = Swift.withUnsafeMutableBytes(of: &val) { copyBytes(to: $0, from: offset..<(offset + 4)) }
        return UInt32(littleEndian: val)
    }
}
