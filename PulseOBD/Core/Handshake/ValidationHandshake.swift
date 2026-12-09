import Foundation

enum HandshakePhase: String, Codable, Equatable, Sendable {
    case unconfigured = "Unconfigured"
    case pairingAdapter = "Pairing adapter"
    case probingDongle = "Validating OBD adapter"
    case identifyingVehicle = "Identifying vehicle"
    case computingCapabilities = "Computing capability matrix"
    case activeTelemetryMode = "Active telemetry mode"
}

struct AdapterCapabilityProfile: Codable, Equatable, Sendable {
    var adapterName: String
    var transportKind: TransportKind
    var firmwareIdentifier: String
    var stnVersion: String?
    var isSTNChipset: Bool
    var supportsLongMessages: Bool
    var supportsFlowControl: Bool
    var supportsMultiFrameISOTP: Bool
    var supportsLowPowerSleep: Bool
    var requiresManualUnplug: Bool
    var measuredLatencyMs: Double
    var estimatedMaxPidsPerSec: Double
}

struct VehicleCapabilityProfile: Codable, Equatable, Sendable {
    var vin: String?
    var calibrationId: String?
    var protocolDescription: String
    var supportedMode01PIDs: Set<String>
    var verifiedExtendedPIDs: Set<String>
}

struct CapabilityMatrix: Codable, Equatable, Sendable {
    let adapter: AdapterCapabilityProfile
    let vehicle: VehicleCapabilityProfile
    let extendedTelemetryEnabled: Bool
    let activeStandardPIDs: Set<String>
    let activeExtendedPIDs: Set<String>
    let recommendedBatchSize: Int
    let backgroundMonitoringEligible: Bool
    let computedAt: Date

    var capabilityTierLabel: String {
        if adapter.isSTNChipset && extendedTelemetryEnabled {
            return "Pro adapter · Extended ECU"
        } else if extendedTelemetryEnabled {
            return "BLE multi-frame · Extended ECU"
        } else if adapter.supportsMultiFrameISOTP {
            return "Standard BLE · Core Mode 01"
        }
        return "Basic adapter · Single-PID Mode 01"
    }
}

/// Executes the Dual-Layer Validation Handshake (Phase A: Dongle Probe, Phase B: Vehicle Discovery)
/// and computes `EffectiveCapabilities = AdapterCapabilities ∩ VehicleCapabilities`.
enum ValidationHandshake {
    static func run(
        client: ELM327Client,
        adapterName: String,
        transportKind: TransportKind,
        candidateExtendedSensors: [OBDSensor],
        onPhaseChange: @Sendable (HandshakePhase) async -> Void
    ) async throws -> CapabilityMatrix {
        await onPhaseChange(.probingDongle)
        let adapterProfile = try await probeAdapter(client: client, adapterName: adapterName, transportKind: transportKind)

        await onPhaseChange(.identifyingVehicle)
        let vehicleProfile = await identifyVehicle(
            client: client,
            adapterProfile: adapterProfile,
            candidateExtendedSensors: candidateExtendedSensors
        )

        await onPhaseChange(.computingCapabilities)
        let matrix = computeMatrix(adapter: adapterProfile, vehicle: vehicleProfile)
        await onPhaseChange(.activeTelemetryMode)
        return matrix
    }

    static func probeAdapter(
        client: ELM327Client,
        adapterName: String,
        transportKind: TransportKind
    ) async throws -> AdapterCapabilityProfile {
        let initInfo = try await client.initialize(adaptiveTiming: true)

        let atiReply = (try? await client.sendCommand("ATI", timeoutSeconds: 1.5)) ?? initInfo.firmware
        let firmware = atiReply.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        let stiReply = (try? await client.sendCommand("STI", timeoutSeconds: 1.0)) ?? "?"
        let stiTrimmed = stiReply.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSTN = !stiTrimmed.isEmpty && !stiTrimmed.contains("?") && !stiTrimmed.uppercased().contains("ERROR")

        let atalReply = (try? await client.sendCommand("ATAL", timeoutSeconds: 1.0)) ?? "?"
        let supportsLong = !atalReply.contains("?") && !atalReply.uppercased().contains("ERROR")

        let cfcReply = (try? await client.sendCommand("ATCFC1", timeoutSeconds: 1.0)) ?? "?"
        let supportsFlow = !cfcReply.contains("?") && !cfcReply.uppercased().contains("ERROR")

        // Measure round-trip latency across 2 quick probes
        let t0 = DispatchTime.now().uptimeNanoseconds
        _ = try? await client.sendCommand("ATRV", timeoutSeconds: 1.2)
        _ = try? await client.sendCommand("0100", timeoutSeconds: 1.5)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 2_000_000.0
        let estHz = min(60.0, max(2.0, 1000.0 / max(15.0, elapsedMs)))

        let multiFrame = supportsLong || supportsFlow || isSTN
        // STN chipsets or known smart BLE dongles (vLinker, OBDLink, iCar Pro 2S) support low-power sleep
        let upperName = adapterName.uppercased()
        let knownSleepBle = upperName.contains("VLINKER") || upperName.contains("OBDLINK") || upperName.contains("VGATE") || upperName.contains("ICAR")
        let supportsSleep = isSTN || (transportKind == .liveBLE && knownSleepBle) || transportKind == .simulator

        return AdapterCapabilityProfile(
            adapterName: adapterName,
            transportKind: transportKind,
            firmwareIdentifier: firmware.isEmpty ? initInfo.firmware : firmware,
            stnVersion: isSTN ? stiTrimmed : nil,
            isSTNChipset: isSTN,
            supportsLongMessages: supportsLong,
            supportsFlowControl: supportsFlow,
            supportsMultiFrameISOTP: multiFrame,
            supportsLowPowerSleep: supportsSleep,
            requiresManualUnplug: !supportsSleep,
            measuredLatencyMs: elapsedMs,
            estimatedMaxPidsPerSec: estHz
        )
    }

    static func identifyVehicle(
        client: ELM327Client,
        adapterProfile: AdapterCapabilityProfile,
        candidateExtendedSensors: [OBDSensor]
    ) async -> VehicleCapabilityProfile {
        try? await client.setHeader("7DF")

        var vin: String?
        if let vinReply = try? await client.sendCommand("0902", timeoutSeconds: 2.0) {
            vin = decodeVIN(from: vinReply)
        }

        var calId: String?
        if let calReply = try? await client.sendCommand("0904", timeoutSeconds: 2.0) {
            calId = decodeASCIIInfo(from: calReply, command: "0904")
        }

        var supportedStd: Set<String> = []
        for baseCmd in ["0100", "0120", "0140", "0160", "0180"] {
            if let reply = try? await client.sendCommand(baseCmd, timeoutSeconds: 1.5) {
                let parsed = PIDDecoder.parseSupportedBitmask(rawReply: reply, baseCommand: baseCmd)
                supportedStd.formUnion(parsed)
                if parsed.isEmpty { break }
            } else {
                break
            }
        }

        // Opportunistic Extended Telemetry Probe (ONLY when adapter supports multi-frame ISO-TP)
        var verifiedExt: Set<String> = []
        if adapterProfile.supportsMultiFrameISOTP {
            struct ExtKey: Hashable { let header: String; let command: String }
            let grouped = Dictionary(grouping: candidateExtendedSensors.filter { !$0.command.isEmpty }) {
                ExtKey(header: $0.header.uppercased(), command: $0.command.uppercased())
            }
            for (key, group) in grouped {
                try? await client.setHeader(key.header.isEmpty ? "7DF" : key.header)
                if let reply = try? await client.sendCommand(key.command, timeoutSeconds: 1.8) {
                    let result = PIDDecoder.decodeSharedMode22(rawReply: reply, command: key.command, sensors: group)
                    for r in result.readings {
                        verifiedExt.insert(r.sensorId)
                    }
                }
            }
            try? await client.setHeader("7DF")
        }

        let dp = (try? await client.sendCommand("ATDP", timeoutSeconds: 1.0))?
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "ISO 15765-4 CAN"

        return VehicleCapabilityProfile(
            vin: vin,
            calibrationId: calId,
            protocolDescription: dp,
            supportedMode01PIDs: supportedStd,
            verifiedExtendedPIDs: verifiedExt
        )
    }

    static func computeMatrix(
        adapter: AdapterCapabilityProfile,
        vehicle: VehicleCapabilityProfile
    ) -> CapabilityMatrix {
        let extendedEnabled = adapter.supportsMultiFrameISOTP && !vehicle.verifiedExtendedPIDs.isEmpty
        let batchSize = (adapter.supportsFlowControl || adapter.supportsLongMessages) ? 6 : 1
        let bgEligible = adapter.transportKind == .liveBLE || adapter.transportKind == .simulator

        return CapabilityMatrix(
            adapter: adapter,
            vehicle: vehicle,
            extendedTelemetryEnabled: extendedEnabled,
            activeStandardPIDs: vehicle.supportedMode01PIDs,
            activeExtendedPIDs: extendedEnabled ? vehicle.verifiedExtendedPIDs : [],
            recommendedBatchSize: batchSize,
            backgroundMonitoringEligible: bgEligible,
            computedAt: Date()
        )
    }

    /// Decodes a 17-character ASCII VIN from a Mode `0902` ISO-TP CAN reply (`49 02 01 <VIN bytes...>`).
    static func decodeVIN(from rawReply: String) -> String? {
        guard let bytes = try? CANFrameParser.parseSingleCommandBytes(rawReply: rawReply, command: "0902") else {
            return nil
        }
        // First byte after 49 02 is typically item count (0x01)
        let asciiBytes = bytes.drop(while: { $0 < 0x30 || $0 > 0x5A })
        let chars = asciiBytes.compactMap { b -> Character? in
            guard (0x30...0x39).contains(b) || (0x41...0x5A).contains(b) else { return nil }
            return Character(UnicodeScalar(b))
        }
        let vin = String(chars)
        return vin.count >= 11 ? String(vin.prefix(17)) : nil
    }

    private static func decodeASCIIInfo(from rawReply: String, command: String) -> String? {
        guard let bytes = try? CANFrameParser.parseSingleCommandBytes(rawReply: rawReply, command: command) else {
            return nil
        }
        let printable = bytes.filter { $0 >= 0x20 && $0 <= 0x7E }
        let str = String(bytes: printable, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return str?.isEmpty == false ? str : nil
    }
}
