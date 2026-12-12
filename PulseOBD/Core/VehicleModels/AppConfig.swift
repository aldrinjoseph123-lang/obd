import Foundation
import SwiftUI

enum PulseDriveMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case eco = "ECO"
    case normal = "NORMAL"
    case sport = "SPORT"
    case n = "N"

    var id: String { rawValue }

    var shortCode: String {
        switch self {
        case .eco: return "ECO"
        case .normal: return "NRM"
        case .sport: return "SPT"
        case .n: return "N"
        }
    }

    var subtitle: String {
        switch self {
        case .eco: return "Calm · efficient"
        case .normal: return "Balanced · clear"
        case .sport: return "Sharp · N Grin Shift ready"
        case .n: return "Track · full N telemetry"
        }
    }

    var defaultSignal: AldrinSignal {
        switch self {
        case .eco: return .mint
        case .normal: return .orange
        case .sport: return .orange
        case .n: return .ion
        }
    }

    func dotColor(isDark: Bool) -> Color {
        switch self {
        case .eco: return Color(dcfString: isDark ? "#4dd0b8" : "#148f77")
        case .normal: return Color(dcfString: isDark ? "#e2a463" : "#b4691e")
        case .sport: return Color(dcfString: isDark ? "#f97316" : "#d9580c")
        case .n: return Color(dcfString: isDark ? "#38bdf8" : "#1d6fe8")
        }
    }
}

enum WidgetStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case heroArc = "Dial"
    case arc = "Arc"
    case bar = "Bar"
    case number = "Digital"
    case sparkline = "Graph"

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        switch raw {
        case "Dial", "Hero Arc": self = .heroArc
        case "Arc", "Radial Arc": self = .arc
        case "Bar", "Bar Gauge": self = .bar
        case "Digital", "Digital KPI": self = .number
        case "Graph", "Sparkline": self = .sparkline
        default: self = .arc
        }
    }
}

struct DashboardWidget: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var sensorId: String
    var style: WidgetStyle
    var span: Int
    var spanRows: Int
    var showPeak: Bool
    var customLabel: String?
    var customMin: Double?
    var customMax: Double?
    var limitLow: Double?
    var limitHigh: Double?
    var customDecimals: Int?
    var accentColorHex: String?

    init(
        id: String = UUID().uuidString,
        sensorId: String,
        style: WidgetStyle = .arc,
        span: Int = 1,
        spanRows: Int = 1,
        showPeak: Bool = true,
        customLabel: String? = nil,
        customMin: Double? = nil,
        customMax: Double? = nil,
        limitLow: Double? = nil,
        limitHigh: Double? = nil,
        customDecimals: Int? = nil,
        accentColorHex: String? = nil
    ) {
        self.id = id
        self.sensorId = sensorId
        self.style = style
        self.span = max(1, min(4, span))
        self.spanRows = max(1, min(2, spanRows))
        self.showPeak = showPeak
        self.customLabel = customLabel
        self.customMin = customMin
        self.customMax = customMax
        self.limitLow = limitLow
        self.limitHigh = limitHigh
        self.customDecimals = customDecimals
        self.accentColorHex = accentColorHex
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sensorId = try c.decode(String.self, forKey: .sensorId)
        style = try c.decodeIfPresent(WidgetStyle.self, forKey: .style) ?? .arc
        span = max(1, min(4, try c.decodeIfPresent(Int.self, forKey: .span) ?? 1))
        spanRows = max(1, min(2, try c.decodeIfPresent(Int.self, forKey: .spanRows) ?? 1))
        showPeak = try c.decodeIfPresent(Bool.self, forKey: .showPeak) ?? true
        customLabel = try c.decodeIfPresent(String.self, forKey: .customLabel)
        customMin = try c.decodeIfPresent(Double.self, forKey: .customMin)
        customMax = try c.decodeIfPresent(Double.self, forKey: .customMax)
        limitLow = try c.decodeIfPresent(Double.self, forKey: .limitLow)
        limitHigh = try c.decodeIfPresent(Double.self, forKey: .limitHigh)
        customDecimals = try c.decodeIfPresent(Int.self, forKey: .customDecimals)
        accentColorHex = try c.decodeIfPresent(String.self, forKey: .accentColorHex)
    }
}

struct DashboardPage: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var columns: Int
    var widgets: [DashboardWidget]

    init(id: String = UUID().uuidString, title: String, subtitle: String = "", columns: Int = 2, widgets: [DashboardWidget]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.columns = max(1, min(4, columns))
        self.widgets = widgets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        columns = max(1, min(4, try c.decodeIfPresent(Int.self, forKey: .columns) ?? 2))
        widgets = try c.decodeIfPresent([DashboardWidget].self, forKey: .widgets) ?? []
    }
}

struct ThemePrefs: Codable, Equatable, Sendable {
    var appearanceMode: DCFAppearanceMode = .opsDark
    var driveMode: PulseDriveMode? = nil
    var signal: AldrinSignal? = nil
    var elantraNBranding: Bool? = nil
    var glassBlur: Bool? = nil
    var openInDriveView: Bool? = nil
    var warnOutOfRange: Bool? = nil
    var shiftLight: Bool = true
    var shiftFlash: Bool = true
    var shiftRpm: Double = 6500
    var smoothGauges: Bool = true
    var keepScreenOn: Bool = true

    var activeDriveMode: PulseDriveMode {
        driveMode ?? .eco
    }

    var activeSignal: AldrinSignal {
        signal ?? .lime
    }

    var isElantraNBrandingEnabled: Bool {
        elantraNBranding ?? true
    }

    var isGlassBlurEnabled: Bool {
        glassBlur ?? true
    }

    var shouldOpenInDriveView: Bool {
        openInDriveView ?? false
    }

    var isWarnOutOfRangeEnabled: Bool {
        warnOutOfRange ?? true
    }
}

struct DetailedUnitPrefs: Codable, Equatable, Sendable {
    var temperature: String = "°C"
    var speed: String = "km/h"
    var boost: String = "bar"
    var otherPressures: String = "kPa"
    var fuelEconomy: String = "L/100km"
    var fuelVolume: String = "Litres"
    var airFlow: String = "g/s"
    var torque: String = "N·m"
    var power: String = "hp"

    static let allMetric = DetailedUnitPrefs()
    static let allUS = DetailedUnitPrefs(
        temperature: "°F",
        speed: "mph",
        boost: "psi",
        otherPressures: "psi",
        fuelEconomy: "mpg (US)",
        fuelVolume: "US gallons",
        airFlow: "lb/min",
        torque: "lb·ft",
        power: "hp"
    )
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
    var detailedUnits: DetailedUnitPrefs? = nil
    var theme: ThemePrefs = ThemePrefs()
    var pages: [DashboardPage] = AppConfig.defaultPages
    var customPids: [OBDSensor] = SensorCatalog.elantraNPack
    var alerts: [AlertRule] = AppConfig.defaultAlerts
    var liveGraphSeriesIds: [String]? = nil
    var singlePidAdapters: Bool = false
    var adaptiveTiming: Bool = true
    var autoReconnect: Bool = true
    var maxStoredTrips: Int = 25
    var cloudSyncEndpointURL: String? = nil
    var localOnlyPrivacyMode: Bool? = nil
    var lastAdapterName: String?
    var lastAdapterUUID: String?

    var activeUnits: DetailedUnitPrefs {
        detailedUnits ?? (unitSystem == .us ? .allUS : .allMetric)
    }

    var activeLiveGraphSeriesIds: [String] {
        liveGraphSeriesIds ?? ["01:0C", "derived:boost", "01:0E"]
    }

    var isLocalOnlyPrivacyEnabled: Bool {
        localOnlyPrivacyMode ?? true
    }

    static let defaultPages: [DashboardPage] = [
        DashboardPage(
            id: "page_n_track",
            title: "N Track",
            subtitle: "Track · full N telemetry",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_nt_gear", sensorId: "C:n_gear", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_nt_rpm", sensorId: "01:0C", style: .number, span: 1, showPeak: true),
                DashboardWidget(id: "w_nt_charge", sensorId: "C:n_tp", style: .arc, span: 1, showPeak: true, customLabel: "Charge"),
                DashboardWidget(id: "w_nt_oil", sensorId: "C:n_oil", style: .arc, span: 1, showPeak: true, customLabel: "Oil temp"),
                DashboardWidget(id: "w_nt_throttle", sensorId: "01:11", style: .bar, span: 1, showPeak: false),
                DashboardWidget(id: "w_nt_timing", sensorId: "01:0E", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_nt_coolant", sensorId: "01:05", style: .arc, span: 1, showPeak: false),
                DashboardWidget(id: "w_nt_dct1", sensorId: "C:n_dct1", style: .arc, span: 1, showPeak: true)
            ]
        ),
        DashboardPage(
            id: "page_drive",
            title: "Drive",
            subtitle: "Everyday performance",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_dr_boost", sensorId: "derived:boost", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_dr_rpm", sensorId: "01:0C", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_dr_speed", sensorId: "01:0D", style: .number, span: 2, showPeak: true),
                DashboardWidget(id: "w_dr_coolant", sensorId: "01:05", style: .arc, span: 1, showPeak: false),
                DashboardWidget(id: "w_dr_iat", sensorId: "01:0F", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_dr_throttle", sensorId: "01:11", style: .bar, span: 2, showPeak: false),
                DashboardWidget(id: "w_dr_timing", sensorId: "01:0E", style: .number, span: 2, showPeak: false)
            ]
        ),
        DashboardPage(
            id: "page_engine",
            title: "Engine",
            subtitle: "Load, trims & traces",
            columns: 3,
            widgets: [
                DashboardWidget(id: "w_en_load", sensorId: "01:04", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_en_absload", sensorId: "01:43", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_en_timing", sensorId: "01:0E", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_en_stft", sensorId: "01:06", style: .number, span: 1, showPeak: false, customLabel: "STFT B1"),
                DashboardWidget(id: "w_en_ltft", sensorId: "01:07", style: .number, span: 1, showPeak: false, customLabel: "LTFT B1"),
                DashboardWidget(id: "w_en_lambda", sensorId: "01:44", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_en_rpm_graph", sensorId: "01:0C", style: .sparkline, span: 3, showPeak: true),
                DashboardWidget(id: "w_en_boost_graph", sensorId: "derived:boost", style: .sparkline, span: 3, showPeak: true)
            ]
        ),
        DashboardPage(
            id: "page_temps",
            title: "Temps",
            subtitle: "Thermal & voltage health",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_tp_coolant", sensorId: "01:05", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_tp_oil", sensorId: "C:n_oil", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_tp_iat", sensorId: "01:0F", style: .arc, span: 1, showPeak: true),
                DashboardWidget(id: "w_tp_ambient", sensorId: "01:46", style: .arc, span: 1, showPeak: false),
                DashboardWidget(id: "w_tp_cat", sensorId: "01:3C", style: .bar, span: 2, showPeak: true, customLabel: "Cat B1S1"),
                DashboardWidget(id: "w_tp_batt", sensorId: "01:42", style: .number, span: 1, showPeak: false, customLabel: "Battery"),
                DashboardWidget(id: "w_tp_ecu", sensorId: "01:42", style: .number, span: 1, showPeak: false, customLabel: "ECU volt")
            ]
        ),
        DashboardPage(
            id: "page_fuel",
            title: "Fuel",
            subtitle: "Mixture, rail & flow",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_fl_maf", sensorId: "01:10", style: .number, span: 1, showPeak: false, customLabel: "Air flow"),
                DashboardWidget(id: "w_fl_rate", sensorId: "01:5E", style: .number, span: 1, showPeak: false, customLabel: "Fuel flow"),
                DashboardWidget(id: "w_fl_afr", sensorId: "01:44", style: .arc, span: 1, showPeak: false, customLabel: "AFR cmd"),
                DashboardWidget(id: "w_fl_level", sensorId: "01:2F", style: .arc, span: 1, showPeak: false, customLabel: "Fuel level"),
                DashboardWidget(id: "w_fl_rail", sensorId: "01:23", style: .bar, span: 2, showPeak: true, customLabel: "Rail abs"),
                DashboardWidget(id: "w_fl_o2", sensorId: "01:34", style: .number, span: 1, showPeak: false),
                DashboardWidget(id: "w_fl_ltft", sensorId: "01:07", style: .number, span: 1, showPeak: false)
            ]
        ),
        DashboardPage(
            id: "page_power",
            title: "Power",
            subtitle: "Torque, boost & delivery",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_pw_ref", sensorId: "01:63", style: .arc, span: 1, showPeak: true, customLabel: "Power"),
                DashboardWidget(id: "w_pw_act", sensorId: "01:62", style: .arc, span: 1, showPeak: true, customLabel: "Torque"),
                DashboardWidget(id: "w_pw_pedal", sensorId: "01:49", style: .bar, span: 2, showPeak: false, customLabel: "Accel"),
                DashboardWidget(id: "w_pw_dmd", sensorId: "01:61", style: .number, span: 1, showPeak: false, customLabel: "Act torque"),
                DashboardWidget(id: "w_pw_wgp", sensorId: "C:n_wgp", style: .number, span: 1, showPeak: false, customLabel: "Wastegate")
            ]
        ),
        DashboardPage(
            id: "page_7",
            title: "Page 7",
            subtitle: "Custom page",
            columns: 2,
            widgets: [
                DashboardWidget(id: "w_p7_rpm", sensorId: "01:0C", style: .bar, span: 1, showPeak: true),
                DashboardWidget(id: "w_p7_speed", sensorId: "01:0D", style: .sparkline, span: 1, showPeak: true),
                DashboardWidget(id: "w_p7_power", sensorId: "01:62", style: .bar, span: 2, showPeak: false, customLabel: "Power")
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
