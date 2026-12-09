import Foundation

enum PollingTier: Int, Codable, CaseIterable, Sendable {
    case tier0Critical = 0      // RPM, Speed, Throttle, Boost/MAP, Load, Gear (10-20 Hz fg, 0 Hz bg)
    case tier1Health = 1        // Coolant, Oil, DCT, Voltage, Fuel Trims, Knock (0.5-2 Hz fg, 0.15 Hz bg)
    case tier2Maintenance = 2   // Fuel Level, Ambient, IAT, Baro (0.1-0.2 Hz fg, 0.03 Hz bg)
    case tier3Diagnostic = 3    // VIN, Bitmasks, DTCs (event-driven)
}

/// Deterministic bus-budget scheduler that prioritizes Tier 0 live signals in foreground
/// and suspends Tier 0 in background while preserving Tier 1-2 health monitoring.
actor TieredScheduler {
    private var lastPolledAt: [String: Date] = [:]
    private var isBackground: Bool = false

    func setBackground(_ background: Bool) {
        isBackground = background
    }

    func reset() {
        lastPolledAt.removeAll()
    }

    static func tier(for sensorId: String) -> PollingTier {
        switch sensorId {
        case "01:0C", "01:0D", "01:11", "01:49", "01:0B", "01:04", "01:43", "derived:boost", "C:n_tp", "C:n_wgp", "C:n_gear":
            return .tier0Critical
        case "01:05", "01:5C", "01:42", "01:06", "01:07", "01:0E", "01:34", "01:44", "01:3C", "C:n_oil", "C:n_dct1", "C:n_dct2", "C:n_kr":
            return .tier1Health
        case "01:2F", "01:46", "01:0F", "01:33", "01:5E", "C:n_iat":
            return .tier2Maintenance
        default:
            return .tier1Health
        }
    }

    func intervalSeconds(for tier: PollingTier) -> TimeInterval? {
        if isBackground {
            switch tier {
            case .tier0Critical: return nil   // Paused (0 Hz) in background
            case .tier1Health: return 6.0     // ~0.16 Hz
            case .tier2Maintenance: return 30.0
            case .tier3Diagnostic: return nil
            }
        } else {
            switch tier {
            case .tier0Critical: return 0.05  // Up to 20 Hz
            case .tier1Health: return 0.75    // ~1.3 Hz
            case .tier2Maintenance: return 8.0
            case .tier3Diagnostic: return nil
            }
        }
    }

    /// Returns sensors due for polling at `now`, ordered by tier priority (`tier0` first).
    func dueSensors(
        from candidates: [OBDSensor],
        now: Date = Date(),
        maxPerCycle: Int = 10
    ) -> [OBDSensor] {
        var due: [(tier: PollingTier, overdue: TimeInterval, sensor: OBDSensor)] = []
        for sensor in candidates where !sensor.command.isEmpty {
            let t = Self.tier(for: sensor.id)
            guard let interval = intervalSeconds(for: t) else { continue }
            let last = lastPolledAt[sensor.id] ?? .distantPast
            let elapsed = now.timeIntervalSince(last)
            if elapsed >= interval {
                due.append((t, elapsed - interval, sensor))
            }
        }
        due.sort {
            if $0.tier.rawValue != $1.tier.rawValue { return $0.tier.rawValue < $1.tier.rawValue }
            return $0.overdue > $1.overdue
        }
        let picked = Array(due.prefix(maxPerCycle).map(\.sensor))
        for s in picked {
            lastPolledAt[s.id] = now
        }
        return picked
    }
}
