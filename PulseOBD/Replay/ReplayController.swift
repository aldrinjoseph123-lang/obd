import Foundation
import SwiftUI

enum ReplaySpeed: Double, CaseIterable, Identifiable, Sendable {
    case normal = 1.0
    case fast2x = 2.0
    case fast5x = 5.0

    var id: Double { rawValue }
    var label: String {
        switch self {
        case .normal: return "1×"
        case .fast2x: return "2×"
        case .fast5x: return "5×"
        }
    }
}

struct ReplayInspectionStep: Identifiable, Equatable, Sendable {
    let id: Int
    let exchange: StoredProtocolExchange
    let rawHex: String
    let decodedReadings: [DecodedReading]
    let errorMessage: String?

    var hasFailure: Bool { errorMessage != nil }
}

/// Offline breakpoint-style replay controller that feeds recorded protocol exchanges through the exact same
/// `CANFrameParser` + `PIDDecoder` + `TelemetryEngine` pipeline as live BLE.
@MainActor
final class ReplayController: ObservableObject {
    @Published private(set) var activeTrip: TripManifest?
    @Published private(set) var steps: [ReplayInspectionStep] = []
    @Published private(set) var currentStepIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    @Published var speed: ReplaySpeed = .normal
    @Published var breakOnFailure: Bool = true
    @Published private(set) var hitBreakpointReason: String?

    private let telemetryEngine: TelemetryEngine
    private let telemetryPublisher: TelemetryPublisher
    private var playTask: Task<Void, Never>?

    init(telemetryEngine: TelemetryEngine, telemetryPublisher: TelemetryPublisher) {
        self.telemetryEngine = telemetryEngine
        self.telemetryPublisher = telemetryPublisher
    }

    var currentStep: ReplayInspectionStep? {
        guard steps.indices.contains(currentStepIndex) else { return nil }
        return steps[currentStepIndex]
    }

    var totalFailuresCount: Int {
        steps.filter(\.hasFailure).count
    }

    func loadTrip(
        manifest: TripManifest,
        exchanges: [StoredProtocolExchange],
        sensors: [OBDSensor]
    ) async {
        stop()
        await telemetryEngine.reset()

        var built: [ReplayInspectionStep] = []
        built.reserveCapacity(exchanges.count)

        for (idx, ex) in exchanges.enumerated() {
            let cmd = ex.command.uppercased().replacingOccurrences(of: " ", with: "")
            let rawData = ex.response.data(using: .ascii) ?? Data()
            let rawHex = rawData.map { String(format: "%02X", $0) }.joined(separator: " ")

            var readings: [DecodedReading] = []
            var errMsg: String?

            if cmd.hasPrefix("AT") || cmd == "STI" || cmd == "03" || cmd == "04" || cmd == "07" ||
                cmd == "0902" || cmd == "0904" ||
                cmd == "0100" || cmd == "0120" || cmd == "0140" || cmd == "0160" {
                // Control / setup / capability discovery commands (clone adapters may answer '?' to optional STI/ATFC)
                let isOptionalProbe = cmd == "STI" || cmd.hasPrefix("ATFC") || cmd == "ATAL"
                if !isOptionalProbe && (ex.response.uppercased().contains("ERROR") || ex.response.contains("?")) {
                    errMsg = "Adapter error on \(cmd): \(ex.response)"
                }
            } else if cmd.hasPrefix("01") && cmd.count > 4 {
                // Batched Mode 01 through shared PIDDecoder
                let pidBytes = stride(from: 2, to: cmd.count - 1, by: 2).compactMap { offset -> UInt8? in
                    let s = cmd.index(cmd.startIndex, offsetBy: offset)
                    let e = cmd.index(s, offsetBy: 2)
                    return UInt8(cmd[s..<e], radix: 16)
                }
                let matchingSensors = sensors.filter { s in
                    guard let b = s.mode01PidByte else { return false }
                    return pidBytes.contains(b)
                }
                let result = PIDDecoder.decodeBatchedMode01(rawReply: ex.response, sensors: matchingSensors, timestamp: ex.timestamp)
                readings = result.readings
                if readings.isEmpty {
                    errMsg = "Batched Mode 01 reply failed to decode any requested PIDs"
                } else if let firstErr = result.errors.first {
                    errMsg = firstErr.localizedDescription
                }
            } else {
                let matchingSensors = sensors.filter { $0.command.uppercased() == cmd }
                if !matchingSensors.isEmpty {
                    let result = PIDDecoder.decodeSharedMode22(rawReply: ex.response, command: cmd, sensors: matchingSensors, timestamp: ex.timestamp)
                    readings = result.readings
                    if let firstErr = result.errors.first {
                        errMsg = firstErr.localizedDescription
                    }
                } else {
                    let upperResp = ex.response.uppercased()
                    if upperResp.contains("NO DATA") || upperResp.contains("ERROR") || upperResp.contains("UNABLE TO CONNECT") || upperResp.contains("?") {
                        errMsg = "Adapter/ECU error on \(cmd): \(ex.response.trimmingCharacters(in: .whitespacesAndNewlines))"
                    }
                }
            }

            built.append(
                ReplayInspectionStep(
                    id: idx,
                    exchange: ex,
                    rawHex: rawHex,
                    decodedReadings: readings,
                    errorMessage: errMsg
                )
            )
        }

        self.activeTrip = manifest
        self.steps = built
        self.currentStepIndex = 0
        self.hitBreakpointReason = nil
        await applyCurrentStep()
    }

    func play() {
        guard !steps.isEmpty else { return }
        if currentStepIndex >= steps.count - 1 {
            currentStepIndex = 0
        }
        isPlaying = true
        hitBreakpointReason = nil
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isPlaying {
                if self.currentStepIndex >= self.steps.count - 1 {
                    self.isPlaying = false
                    break
                }
                let nextIdx = self.currentStepIndex + 1
                let delayMs = max(25.0, min(650.0, self.steps[nextIdx].exchange.latencyMs + 45.0)) / self.speed.rawValue
                try? await Task.sleep(nanoseconds: UInt64(delayMs * 1_000_000))
                guard !Task.isCancelled && self.isPlaying else { break }

                self.currentStepIndex = nextIdx
                await self.applyCurrentStep()

                if self.breakOnFailure, let err = self.steps[nextIdx].errorMessage {
                    self.isPlaying = false
                    self.hitBreakpointReason = "Breakpoint hit at step #\(nextIdx + 1) (\(self.steps[nextIdx].exchange.command)): \(err)"
                    break
                }
            }
        }
    }

    func pause() {
        isPlaying = false
        playTask?.cancel()
        playTask = nil
    }

    func stop() {
        pause()
        activeTrip = nil
        steps = []
        currentStepIndex = 0
        hitBreakpointReason = nil
    }

    func stepNext() async {
        pause()
        guard currentStepIndex + 1 < steps.count else { return }
        currentStepIndex += 1
        await applyCurrentStep()
    }

    func stepPrevious() async {
        pause()
        guard currentStepIndex > 0 else { return }
        currentStepIndex -= 1
        await applyCurrentStep()
    }

    func jumpToNextFailure() async {
        pause()
        if let idx = steps.indices.first(where: { $0 > currentStepIndex && steps[$0].hasFailure })
            ?? steps.indices.first(where: { steps[$0].hasFailure }) {
            currentStepIndex = idx
            await applyCurrentStep()
            hitBreakpointReason = steps[idx].errorMessage
        }
    }

    func seek(to index: Int) async {
        pause()
        guard steps.indices.contains(index) else { return }
        await telemetryEngine.reset()
        // Replay state up to target index deterministically
        for i in 0...index {
            if !steps[i].decodedReadings.isEmpty {
                await telemetryEngine.ingest(steps[i].decodedReadings)
            }
        }
        currentStepIndex = index
        hitBreakpointReason = steps[index].errorMessage
        await telemetryPublisher.refreshImmediately()
    }

    private func applyCurrentStep() async {
        guard steps.indices.contains(currentStepIndex) else { return }
        let step = steps[currentStepIndex]
        if !step.decodedReadings.isEmpty {
            await telemetryEngine.ingest(step.decodedReadings)
        }
        if let err = step.errorMessage {
            hitBreakpointReason = err
        } else {
            hitBreakpointReason = nil
        }
        await telemetryPublisher.refreshImmediately()
    }
}
