import Foundation
import CryptoKit
import Compression

struct UnifiedSyncEnvelope: Codable, Equatable, Sendable {
    let envelopeVersion: String
    let syncMode: String
    let metadata: EnvelopeMetadata
    let events: [EnvelopeEvent]
    let timeseries: ColumnarTimeseries

    enum CodingKeys: String, CodingKey {
        case envelopeVersion = "envelope_version"
        case syncMode = "sync_mode"
        case metadata
        case events
        case timeseries
    }
}

struct EnvelopeMetadata: Codable, Equatable, Sendable {
    let tripId: String
    let vehicleId: String
    let startedAtUtc: Date
    let schemaProfile: String
    let adapterName: String
    let capabilityTier: String
    let extendedTelemetryEnabled: Bool
    let ambientContext: AmbientContext

    enum CodingKeys: String, CodingKey {
        case tripId = "trip_id"
        case vehicleId = "vehicle_id"
        case startedAtUtc = "started_at_utc"
        case schemaProfile = "schema_profile"
        case adapterName = "adapter_name"
        case capabilityTier = "capability_tier"
        case extendedTelemetryEnabled = "extended_telemetry_enabled"
        case ambientContext = "ambient_context"
    }
}

struct AmbientContext: Codable, Equatable, Sendable {
    let regionClimate: String
    let ambientTempC: Double?
    let elevationM: Double?

    enum CodingKeys: String, CodingKey {
        case regionClimate = "region_climate"
        case ambientTempC = "ambient_temp_c"
        case elevationM = "elevation_m"
    }
}

struct EnvelopeEvent: Codable, Equatable, Sendable {
    let seq: Int
    let tsOffsetMs: Int64
    let type: String
    let deltas: [String: Double]?
    let metric: String?
    let severity: String?
    let value: Double?

    enum CodingKeys: String, CodingKey {
        case seq
        case tsOffsetMs = "ts_offset_ms"
        case type
        case deltas
        case metric
        case severity
        case value
    }
}

struct ColumnarTimeseries: Codable, Equatable, Sendable {
    let encoding: String
    let sampleCount: Int
    let baseTsMs: Int64
    let tsDeltasB64: String
    let channels: [String: String]

    enum CodingKeys: String, CodingKey {
        case encoding
        case sampleCount = "sample_count"
        case baseTsMs = "base_ts_ms"
        case tsDeltasB64 = "ts_deltas_b64"
        case channels
    }
}

enum UnifiedEnvelopeBuilder {
    static func hashedVehicleID(vin: String?) -> String {
        let source = (vin?.isEmpty == false) ? vin! : "UNIDENTIFIED_VEHICLE"
        let digest = SHA256.hash(data: Data(source.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "veh_sha256_\(hex)"
    }

    static func build(
        manifest: TripManifest,
        capabilityMatrix: CapabilityMatrix?,
        samples: [StoredTelemetrySample],
        deltaEvents: [EnvelopeEvent],
        ambientTempC: Double?,
        syncMode: String = "offline_batch"
    ) -> UnifiedSyncEnvelope {
        let vin = capabilityMatrix?.vehicle.vin
        let climateZone: String = {
            guard let t = ambientTempC else { return "temperate_unknown" }
            if t >= 35.0 { return "arid_hot" }
            if t <= 0.0 { return "cold_freezing" }
            return "temperate"
        }()

        let meta = EnvelopeMetadata(
            tripId: manifest.tripId,
            vehicleId: hashedVehicleID(vin: vin),
            startedAtUtc: manifest.startedAt,
            schemaProfile: (capabilityMatrix?.extendedTelemetryEnabled ?? false) ? "sae_j1979_v1+oem_ext_2026" : "sae_j1979_v1",
            adapterName: manifest.adapterName,
            capabilityTier: capabilityMatrix?.capabilityTierLabel ?? manifest.transportKind.rawValue,
            extendedTelemetryEnabled: capabilityMatrix?.extendedTelemetryEnabled ?? false,
            ambientContext: AmbientContext(regionClimate: climateZone, ambientTempC: ambientTempC, elevationM: nil)
        )

        let timeseries = encodeColumnar(samples: samples, fallbackStart: manifest.startedAt)
        return UnifiedSyncEnvelope(
            envelopeVersion: "2.0",
            syncMode: syncMode,
            metadata: meta,
            events: deltaEvents,
            timeseries: timeseries
        )
    }

    static func encodeColumnar(samples: [StoredTelemetrySample], fallbackStart: Date) -> ColumnarTimeseries {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        let baseTsMs = sorted.first.map { Int64($0.timestamp.timeIntervalSince1970 * 1000.0) }
            ?? Int64(fallbackStart.timeIntervalSince1970 * 1000.0)

        var tsDeltas: [Int64] = []
        tsDeltas.reserveCapacity(sorted.count)
        var prevTs = baseTsMs
        for s in sorted {
            let ms = Int64(s.timestamp.timeIntervalSince1970 * 1000.0)
            tsDeltas.append(ms - prevTs)
            prevTs = ms
        }

        let tsData = tsDeltas.withUnsafeBufferPointer { buf in
            Data(buffer: buf)
        }
        let tsB64 = compressZlib(tsData).base64EncodedString()

        let byChannel = Dictionary(grouping: sorted, by: \.sensorId)
        var encodedChannels: [String: String] = [:]
        for (sensorId, rows) in byChannel {
            let vals = rows.map(\.value)
            let raw = vals.withUnsafeBufferPointer { buf in Data(buffer: buf) }
            encodedChannels[sensorId] = compressZlib(raw).base64EncodedString()
        }

        return ColumnarTimeseries(
            encoding: "columnar_dod_zlib",
            sampleCount: sorted.count,
            baseTsMs: baseTsMs,
            tsDeltasB64: tsB64,
            channels: encodedChannels
        )
    }

    static func decodeTimestamps(from timeseries: ColumnarTimeseries) -> [Int64] {
        guard let compressed = Data(base64Encoded: timeseries.tsDeltasB64),
              let raw = decompressZlib(compressed, expectedMaxBytes: max(4096, timeseries.sampleCount * 8 + 1024)) else {
            return []
        }
        let count = raw.count / MemoryLayout<Int64>.size
        var deltas = [Int64](repeating: 0, count: count)
        _ = deltas.withUnsafeMutableBytes { dst in
            raw.copyBytes(to: dst)
        }
        var out: [Int64] = []
        out.reserveCapacity(count)
        var acc = timeseries.baseTsMs
        for d in deltas {
            acc += d
            out.append(acc)
        }
        return out
    }

    static func decodeChannelValues(base64: String, expectedCount: Int) -> [Double] {
        guard let compressed = Data(base64Encoded: base64),
              let raw = decompressZlib(compressed, expectedMaxBytes: max(4096, expectedCount * 8 + 1024)) else {
            return []
        }
        let count = raw.count / MemoryLayout<Double>.size
        var vals = [Double](repeating: 0, count: count)
        _ = vals.withUnsafeMutableBytes { dst in
            raw.copyBytes(to: dst)
        }
        return vals
    }

    static func compressZlib(_ data: Data) -> Data {
        guard !data.isEmpty else { return Data() }
        let dstSize = max(128, data.count + 64)
        var out = Data(count: dstSize)
        let compressedCount = out.withUnsafeMutableBytes { dstBuf in
            data.withUnsafeBytes { srcBuf in
                compression_encode_buffer(
                    dstBuf.bindMemory(to: UInt8.self).baseAddress!,
                    dstSize,
                    srcBuf.bindMemory(to: UInt8.self).baseAddress!,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        if compressedCount == 0 {
            return data
        }
        return out.prefix(compressedCount)
    }

    static func decompressZlib(_ data: Data, expectedMaxBytes: Int) -> Data? {
        guard !data.isEmpty else { return Data() }
        var out = Data(count: expectedMaxBytes)
        let decompressedCount = out.withUnsafeMutableBytes { dstBuf in
            data.withUnsafeBytes { srcBuf in
                compression_decode_buffer(
                    dstBuf.bindMemory(to: UInt8.self).baseAddress!,
                    expectedMaxBytes,
                    srcBuf.bindMemory(to: UInt8.self).baseAddress!,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decompressedCount > 0 else { return nil }
        return out.prefix(decompressedCount)
    }
}
