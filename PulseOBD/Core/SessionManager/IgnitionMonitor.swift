import Foundation

public enum IgnitionState: String, Sendable, Codable, Equatable {
    case active
    case idlingStandby
    case ignitionOffDetected
}

public struct IgnitionEvaluation: Sendable, Equatable {
    public let state: IgnitionState
    public let shouldEnterLowPowerSleep: Bool
    public let reason: String?

    public init(state: IgnitionState, shouldEnterLowPowerSleep: Bool, reason: String? = nil) {
        self.state = state
        self.shouldEnterLowPowerSleep = shouldEnterLowPowerSleep
        self.reason = reason
    }
}

/// Phase 3: 12V Car Battery Guard & Ignition-Off Lifecycle Monitor.
/// Tracks engine RPM and battery voltage (or sustained transport silence) so an OBD adapter
/// does not drain the 12V starter battery when the vehicle is parked.
public actor IgnitionMonitor {
    public let voltageThreshold: Double
    public let rpmThreshold: Double
    public let shutdownSustainSeconds: TimeInterval
    public let linkTimeoutSeconds: TimeInterval

    private var lowVoltageStartTime: TimeInterval?
    private var lastValidSampleTime: TimeInterval?
    private var hasTriggeredShutdown = false

    public init(
        voltageThreshold: Double = 12.75,
        rpmThreshold: Double = 50.0,
        shutdownSustainSeconds: TimeInterval = 20.0,
        linkTimeoutSeconds: TimeInterval = 60.0
    ) {
        self.voltageThreshold = voltageThreshold
        self.rpmThreshold = rpmThreshold
        self.shutdownSustainSeconds = shutdownSustainSeconds
        self.linkTimeoutSeconds = linkTimeoutSeconds
    }

    public func reset() {
        lowVoltageStartTime = nil
        lastValidSampleTime = nil
        hasTriggeredShutdown = false
    }

    /// Evaluates current telemetry readings against 12V battery guard thresholds.
    public func evaluate(
        rpm: Double?,
        voltage: Double?,
        timestamp: TimeInterval
    ) -> IgnitionEvaluation {
        if hasTriggeredShutdown {
            return IgnitionEvaluation(
                state: .ignitionOffDetected,
                shouldEnterLowPowerSleep: false,
                reason: "Shutdown already triggered for this session"
            )
        }

        if let rpm, let voltage {
            lastValidSampleTime = timestamp

            if rpm <= rpmThreshold && voltage < voltageThreshold {
                let start = lowVoltageStartTime ?? timestamp
                lowVoltageStartTime = start
                let elapsed = timestamp - start
                if elapsed >= shutdownSustainSeconds {
                    hasTriggeredShutdown = true
                    return IgnitionEvaluation(
                        state: .ignitionOffDetected,
                        shouldEnterLowPowerSleep: true,
                        reason: String(format: "Engine off and voltage %.2fV below %.2fV for %.0fs", voltage, voltageThreshold, elapsed)
                    )
                }
                return IgnitionEvaluation(state: .idlingStandby, shouldEnterLowPowerSleep: false)
            } else {
                // Alternator charging or engine cranking recovered
                lowVoltageStartTime = nil
                return IgnitionEvaluation(state: .active, shouldEnterLowPowerSleep: false)
            }
        }

        if let lastSample = lastValidSampleTime, (timestamp - lastSample) >= linkTimeoutSeconds {
            hasTriggeredShutdown = true
            return IgnitionEvaluation(
                state: .ignitionOffDetected,
                shouldEnterLowPowerSleep: true,
                reason: String(format: "No valid telemetry frames for %.0fs", timestamp - lastSample)
            )
        }

        return IgnitionEvaluation(state: .active, shouldEnterLowPowerSleep: false)
    }
}
