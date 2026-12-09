import Foundation
import SwiftUI
import UIKit

enum WidgetStyle: String, Codable, CaseIterable, Identifiable {
    case heroArc = "Hero Arc"
    case arc = "Radial Arc"
    case bar = "Bar Gauge"
    case number = "Digital KPI"
    case sparkline = "Sparkline"

    var id: String { rawValue }
}

struct DashboardWidget: Identifiable, Codable, Hashable {
    var id: String
    var sensorId: String
    var style: WidgetStyle
    var span: Int // 1 or 2 columns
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

struct DashboardPage: Identifiable, Codable, Hashable {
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

enum DriveTheme: String, Codable, CaseIterable, Identifiable {
    case nTrack = "N Track"
    case performanceBlue = "Performance Blue"
    case midnightStealth = "Midnight Stealth"
    case amberStreet = "Amber Street"

    var id: String { rawValue }

    var primaryAccent: Color {
        switch self {
        case .nTrack: return Color(red: 0.00, green: 0.68, blue: 0.94)          // Hyundai N Performance Blue
        case .performanceBlue: return Color(red: 0.16, green: 0.75, blue: 1.00)
        case .midnightStealth: return Color(red: 0.48, green: 0.65, blue: 0.98)
        case .amberStreet: return Color(red: 1.00, green: 0.58, blue: 0.14)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .nTrack: return Color(red: 0.91, green: 0.14, blue: 0.16)          // N Red livery stripe
        case .performanceBlue: return Color(red: 0.94, green: 0.25, blue: 0.25)
        case .midnightStealth: return Color(red: 0.25, green: 0.85, blue: 0.65)
        case .amberStreet: return Color(red: 0.95, green: 0.26, blue: 0.21)
        }
    }

    var backgroundTop: Color {
        switch self {
        case .nTrack: return Color(red: 0.05, green: 0.07, blue: 0.10)
        case .performanceBlue: return Color(red: 0.04, green: 0.08, blue: 0.14)
        case .midnightStealth: return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .amberStreet: return Color(red: 0.08, green: 0.06, blue: 0.05)
        }
    }

    var backgroundBottom: Color {
        switch self {
        case .nTrack: return Color(red: 0.02, green: 0.03, blue: 0.05)
        case .performanceBlue: return Color(red: 0.02, green: 0.04, blue: 0.08)
        case .midnightStealth: return Color(red: 0.01, green: 0.01, blue: 0.02)
        case .amberStreet: return Color(red: 0.03, green: 0.02, blue: 0.02)
        }
    }

    var glassFill: Color {
        Color.white.opacity(0.055)
    }

    var glassBorder: Color {
        Color.white.opacity(0.11)
    }
}

struct ThemePrefs: Codable, Equatable {
    var driveTheme: DriveTheme = .nTrack
    var nBranding: Bool = true
    var shiftLight: Bool = true
    var shiftFlash: Bool = true
    var shiftRpm: Double = 6500
    var smoothGauges: Bool = true
    var keepScreenOn: Bool = true
}

struct AlertRule: Identifiable, Codable, Hashable {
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

struct TripRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var startedAt: Date
    var endedAt: Date
    var durationSec: TimeInterval
    var distanceKm: Double
    var maxRpm: Double
    var maxSpeedKmh: Double
    var maxBoostKpa: Double
    var maxOilTempC: Double?
    var pinned: Bool = false
}

struct CarStatus: Equatable {
    var doorFL: Bool? = false
    var doorFR: Bool? = false
    var doorRL: Bool? = false
    var doorRR: Bool? = false
    var hood: Bool? = false
    var trunk: Bool? = false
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

struct DiagnosticTroubleCode: Identifiable, Hashable {
    var id: String { "\(isPending ? "P" : "C")-\(code)" }
    let code: String
    let isPending: Bool
    let description: String
}

struct AppConfig: Codable {
    var presetVersion: Int = 1
    var unitSystem: UnitSystem = .metric
    var theme: ThemePrefs = ThemePrefs()
    var pages: [DashboardPage] = AppConfig.defaultPages
    var customPids: [OBDSensor] = SensorCatalog.elantraNPack
    var alerts: [AlertRule] = AppConfig.defaultAlerts
    var singlePidAdapters: Bool = false
    var adaptiveTiming: Bool = true
    var autoReconnect: Bool = true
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

extension Font {
    static func urbanist(_ size: CGFloat, weight: Font.Weight = .regular, italic: Bool = false) -> Font {
        // Variable font Urbanist-Roman / Urbanist-Italic registered in Info.plist;
        // falls back cleanly to system rounded if variable weight isn't matched.
        let name = italic ? "UrbanistItalic-Regular" : "UrbanistRoman-Regular"
        if UIFont(name: name, size: size) != nil {
            return .custom(name, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .rounded)
    }
}
