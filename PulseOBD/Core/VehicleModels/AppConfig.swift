import Foundation
import SwiftUI

enum WidgetStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case heroArc = "Hero Arc"
    case arc = "Radial Arc"
    case bar = "Bar Gauge"
    case number = "Digital KPI"
    case sparkline = "Sparkline"

    var id: String { rawValue }
}

struct DashboardWidget: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var sensorId: String
    var style: WidgetStyle
    var span: Int
    var showPeak: Bool
    var customLabel: String?

    init(
        id: String = UUID().uuidString,
        sensorId: String,
        style: WidgetStyle = .arc,
        span: Int = 1,
        showPeak: Bool = true,
        customLabel: String? = nil
    ) {
        self.id = id
        self.sensorId = sensorId
        self.style = style
        self.span = max(1, min(2, span))
        self.showPeak = showPeak
        self.customLabel = customLabel
    }
}

struct DashboardPage: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var widgets: [DashboardWidget]

    init(id: String = UUID().uuidString, title: String, subtitle: String = "", widgets: [DashboardWidget]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.widgets = widgets
    }
}

enum DriveTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case system = "Native iOS"
    case nPerformance = "N Performance"
    case amber = "Amber Sport"

    var id: String { rawValue }

    var primaryAccent: Color {
        switch self {
        case .system: return Color.accentColor
        case .nPerformance: return Color(red: 0.00, green: 0.68, blue: 0.94)
        case .amber: return Color.orange
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .system: return Color.red
        case .nPerformance: return Color(red: 0.91, green: 0.14, blue: 0.16)
        case .amber: return Color.red
        }
    }
}

struct ThemePrefs: Codable, Equatable, Sendable {
    var driveTheme: DriveTheme = .nPerformance
    var nBranding: Bool = true
    var shiftLight: Bool = true
    var shiftFlash: Bool = true
    var shiftRpm: Double = 6500
    var smoothGauges: Bool = true
    var keepScreenOn: Bool = true
}

struct AlertRule: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var sensorId: String
    var enabled: Bool
    var limitHigh: Double?
    var limitLow: Double?
    var vibrate: Bool
    var sound: Bool

    init(
        id: String = UUID().uuidString,
        sensorId: String,
        enabled: Bool = true,
        limitHigh: Double? = nil,
        limitLow: Double? = nil,
        vibrate: Bool = true,
        sound: Bool = false
    ) {
        self.id = id
        self.sensorId = sensorId
        self.enabled = enabled
        self.limitHigh = limitHigh
        self.limitLow = limitLow
        self.vibrate = vibrate
        self.sound = sound
    }
}

struct VehicleProfile: Codable, Equatable, Sendable {
    var name: String = "2024 Hyundai Elantra N"
    var transmission: String = "8-Speed Wet DCT"
    var canProtocolHint: String = "ISO 15765-4 CAN 11/500"
}

struct CarStatus: Equatable, Sendable {
    var doorFL: Bool = false
    var doorFR: Bool = false
    var doorRL: Bool = false
    var doorRR: Bool = false
    var hood: Bool = false
    var trunk: Bool = false
    var headLamps: Bool = false
    var lowBeam: Bool = false
    var highBeam: Bool = false
    var hazard: Bool = false
    var turnL: Bool = false
    var turnR: Bool = false
    var parked: Bool = true
    var handbrake: Bool = true
    var brake: Bool = false
}

enum SessionLifecycleState: Equatable, Sendable {
    case idle
    case scanning
    case connecting(String)
    case connected(String)
    case recording(adapter: String, kind: TransportKind)
    case interrupted(String)
    case replaying(tripId: String)
    case error(String)

    var isLiveOrSimulated: Bool {
        switch self {
        case .connected, .recording: return true
        default: return false
        }
    }

    var isReplaying: Bool {
        if case .replaying = self { return true }
        return false
    }

    var shortLabel: String {
        switch self {
        case .idle: return "Disconnected"
        case .scanning: return "Scanning…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .connected(let name): return "Connected · \(name)"
        case .recording(let adapter, let kind):
            return kind == .simulator ? "Simulator · Recording" : "Recording · \(adapter)"
        case .interrupted(let msg): return "Interrupted: \(msg)"
        case .replaying: return "Offline Replay"
        case .error(let msg): return "Error: \(msg)"
        }
    }
}

struct AppConfig: Codable, Sendable {
    var schemaVersion: Int = 2
    var vehicleProfile: VehicleProfile = VehicleProfile()
    var unitSystem: UnitSystem = .metric
    var theme: ThemePrefs = ThemePrefs()
    var pages: [DashboardPage] = AppConfig.defaultPages
    var customPids: [OBDSensor] = SensorCatalog.elantraNPack
    var alerts: [AlertRule] = AppConfig.defaultAlerts
    var singlePidAdapters: Bool = false
    var adaptiveTiming: Bool = true
    var autoReconnect: Bool = true
    var maxStoredTrips: Int = 25
    var lastAdapterName: String?
    var lastAdapterUUID: String?

    static let defaultPages: [DashboardPage] = [
        DashboardPage(
            id: "page_track",
            title: "N Track",
            subtitle: "Track · full N telemetry",
            widgets: [
                DashboardWidget(id: "w_rpm", sensorId: "01:0C", style: .heroArc, span: 2, showPeak: true),
                DashboardWidget(id: "w_boost", sensorId: "derived:boost", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_oil", sensorId: "C:n_oil", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_coolant", sensorId: "01:05", style: .bar, span: 1, showPeak: false),
                DashboardWidget(id: "w_dct1", sensorId: "C:n_dct1", style: .bar, span: 1, showPeak: true),
                DashboardWidget(id: "w_throttle", sensorId: "01:11", style: .sparkline, span: 1, showPeak: false),
                DashboardWidget(id: "w_gear", sensorId: "C:n_gear", style: .number, span: 1, showPeak: false)
            ]
        ),
        DashboardPage(
            id: "page_air_fuel",
            title: "Air & Boost",
            subtitle: "Turbo, intake & knock",
            widgets: [
                DashboardWidget(id: "w_nturbo", sensorId: "C:n_tp", style: .heroArc, span: 2, showPeak: true),
                DashboardWidget(id: "w_iat", sensorId: "01:0F", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_wgp", sensorId: "C:n_wgp", style: .bar, span: 1, showPeak: false),
                DashboardWidget(id: "w_kr", sensorId: "C:n_kr", style: .sparkline, span: 2, showPeak: true),
                DashboardWidget(id: "w_afr", sensorId: "01:34", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_timing", sensorId: "01:0E", style: .number, span: 1, showPeak: false)
            ]
        ),
        DashboardPage(
            id: "page_street",
            title: "Street",
            subtitle: "Daily driving essentials",
            widgets: [
                DashboardWidget(id: "w_speed", sensorId: "01:0D", style: .heroArc, span: 2, showPeak: true),
                DashboardWidget(id: "w_coolant_s", sensorId: "01:05", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_volt", sensorId: "01:42", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_fuel", sensorId: "01:2F", style: .bar, span: 2, showPeak: false),
                DashboardWidget(id: "w_stft", sensorId: "01:06", style: .sparkline, span: 1, showPeak: false),
                DashboardWidget(id: "w_ltft", sensorId: "01:07", style: .sparkline, span: 1, showPeak: false)
            ]
        )
    ]

    static let defaultAlerts: [AlertRule] = [
        AlertRule(id: "a_coolant", sensorId: "01:05", enabled: true, limitHigh: 112, limitLow: nil, vibrate: true, sound: true),
        AlertRule(id: "a_oil", sensorId: "C:n_oil", enabled: true, limitHigh: 130, limitLow: nil, vibrate: true, sound: true),
        AlertRule(id: "a_dct1", sensorId: "C:n_dct1", enabled: true, limitHigh: 130, limitLow: nil, vibrate: true, sound: true),
        AlertRule(id: "a_volt", sensorId: "01:42", enabled: true, limitHigh: 15.5, limitLow: 11.8, vibrate: true, sound: false)
    ]
}
