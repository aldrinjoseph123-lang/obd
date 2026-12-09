import Foundation

struct DecodedReading: Sendable, Equatable {
    let sensorId: String
    let value: Double
    let rawBytes: [UInt8]
    let unit: String
    let timestamp: Date
}

/// Shared PID decoding pipeline used identically by live polling and offline replay.
enum PIDDecoder {
    static func decodeSingleReply(rawReply: String, sensor: OBDSensor, timestamp: Date = Date()) throws -> DecodedReading {
        let bytes = try CANFrameParser.parseSingleCommandBytes(rawReply: rawReply, command: sensor.command)
        do {
            let value = try FormulaEvaluator.evaluate(sensor.formula, bytes: bytes)
            guard value.isFinite else {
                throw OBDError.formulaFailed(sensorId: sensor.id, reason: "Non-finite result")
            }
            return DecodedReading(sensorId: sensor.id, value: value, rawBytes: bytes, unit: sensor.unit, timestamp: timestamp)
        } catch let err as FormulaEvaluator.EvalError {
            throw OBDError.formulaFailed(sensorId: sensor.id, reason: err.localizedDescription)
        }
    }

    static func decodeBatchedMode01(rawReply: String, sensors: [OBDSensor], timestamp: Date = Date()) -> (readings: [DecodedReading], errors: [OBDError]) {
        let pids = sensors.compactMap(\.mode01PidByte)
        let parsedMap = CANFrameParser.parseBatchedMode01Reply(rawReply: rawReply, requestedPIDs: pids)
        var readings: [DecodedReading] = []
        var errors: [OBDError] = []

        for sensor in sensors {
            guard let pid = sensor.mode01PidByte, let bytes = parsedMap[pid] else { continue }
            do {
                let value = try FormulaEvaluator.evaluate(sensor.formula, bytes: bytes)
                if value.isFinite {
                    readings.append(DecodedReading(sensorId: sensor.id, value: value, rawBytes: bytes, unit: sensor.unit, timestamp: timestamp))
                }
            } catch {
                errors.append(.formulaFailed(sensorId: sensor.id, reason: error.localizedDescription))
            }
        }
        return (readings, errors)
    }

    static func decodeSharedMode22(rawReply: String, command: String, sensors: [OBDSensor], timestamp: Date = Date()) -> (readings: [DecodedReading], errors: [OBDError]) {
        do {
            let bytes = try CANFrameParser.parseSingleCommandBytes(rawReply: rawReply, command: command)
            var readings: [DecodedReading] = []
            var errors: [OBDError] = []
            for sensor in sensors {
                do {
                    let value = try FormulaEvaluator.evaluate(sensor.formula, bytes: bytes)
                    if value.isFinite {
                        readings.append(DecodedReading(sensorId: sensor.id, value: value, rawBytes: bytes, unit: sensor.unit, timestamp: timestamp))
                    }
                } catch {
                    errors.append(.formulaFailed(sensorId: sensor.id, reason: error.localizedDescription))
                }
            }
            return (readings, errors)
        } catch let err as OBDError {
            return ([], [err])
        } catch {
            return ([], [.malformedReply(command: command, raw: rawReply)])
        }
    }

    static func parseSupportedBitmask(rawReply: String, baseCommand: String) -> Set<String> {
        guard let bytes = try? CANFrameParser.parseSingleCommandBytes(rawReply: rawReply, command: baseCommand),
              bytes.count >= 4,
              let baseOffset = UInt8(baseCommand.dropFirst(2), radix: 16) else {
            return []
        }
        var supported: Set<String> = []
        for byteIdx in 0..<4 {
            let b = bytes[byteIdx]
            for bit in 0..<8 {
                if ((b >> (7 - bit)) & 1) == 1 {
                    let pidNum = Int(baseOffset) + byteIdx * 8 + bit + 1
                    supported.insert(String(format: "01:%02X", pidNum))
                }
            }
        }
        return supported
    }
}
