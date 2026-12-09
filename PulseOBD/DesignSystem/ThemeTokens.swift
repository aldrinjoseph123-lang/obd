import SwiftUI
import UIKit

enum DCFAppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case opsDark = "Ops Dark"
    case calmLight = "Calm Light"

    var id: String { rawValue }
    var colorScheme: ColorScheme { self == .opsDark ? .dark : .light }
}

struct DCFPalette: Sendable {
    let bg: Color
    let bgRaised: Color
    let surface: Color
    let surface2: Color
    let line: Color
    let ink: Color
    let ink2: Color
    let ink3: Color
    let accent: Color
    let onAccent: Color
    let success: Color
    let warning: Color
    let danger: Color
    let info: Color
    let glassFill: Color
    let glassEdge: Color
    let scrim: Color

    static func palette(for mode: DCFAppearanceMode, themeFile: DCFThemeDocument = .loaded) -> DCFPalette {
        let ramp = mode == .opsDark ? themeFile.color.opsDark : themeFile.color.calmLight
        return DCFPalette(
            bg: Color(dcfString: ramp.bg),
            bgRaised: Color(dcfString: ramp.bgRaised),
            surface: Color(dcfString: ramp.surface),
            surface2: Color(dcfString: ramp.surface2),
            line: Color(dcfString: ramp.line),
            ink: Color(dcfString: ramp.ink),
            ink2: Color(dcfString: ramp.ink2),
            ink3: Color(dcfString: ramp.ink3),
            accent: Color(dcfString: themeFile.theme.accent),
            onAccent: Color(dcfString: themeFile.theme.onAccent),
            success: Color(dcfString: ramp.success),
            warning: Color(dcfString: ramp.warning),
            danger: Color(dcfString: ramp.danger),
            info: Color(dcfString: ramp.info),
            glassFill: Color(dcfString: ramp.glassFill),
            glassEdge: Color(dcfString: ramp.glassEdge),
            scrim: Color(dcfString: ramp.scrim)
        )
    }
}

struct DCFThemeDocument: Decodable, Sendable {
    struct ThemeBlock: Decodable, Sendable {
        let name: String
        let mode: String
        let accent: String
        let onAccent: String
        let fontFamily: String
    }
    struct ColorRamp: Decodable, Sendable {
        let bg: String
        let bgRaised: String
        let surface: String
        let surface2: String
        let line: String
        let ink: String
        let ink2: String
        let ink3: String
        let success: String
        let warning: String
        let danger: String
        let info: String
        let glassFill: String
        let glassEdge: String
        let scrim: String
    }
    struct ColorBlock: Decodable, Sendable {
        let calmLight: ColorRamp
        let opsDark: ColorRamp
        enum CodingKeys: String, CodingKey {
            case calmLight = "calm-light"
            case opsDark = "ops-dark"
        }
    }

    let theme: ThemeBlock
    let color: ColorBlock

    static let loaded: DCFThemeDocument = {
        if let url = Bundle.main.url(forResource: "dcf-theme", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let doc = try? JSONDecoder().decode(DCFThemeDocument.self, from: data) {
            return doc
        }
        return DCFThemeDocument(
            theme: ThemeBlock(name: "PulseOBD", mode: "ops-dark", accent: "#FF7A3D", onAccent: "#0B0B0C", fontFamily: "Urbanist"),
            color: ColorBlock(
                calmLight: ColorRamp(
                    bg: "#F4F4F2", bgRaised: "#FAFAF9", surface: "#FFFFFF", surface2: "#F0F0EE",
                    line: "rgba(11,11,12,0.08)", ink: "#0B0B0C", ink2: "#5F5F64", ink3: "#A8A8AD",
                    success: "#1F9D57", warning: "#B7791F", danger: "#D93036", info: "#2563EB",
                    glassFill: "rgba(255,255,255,0.62)", glassEdge: "rgba(255,255,255,0.70)", scrim: "rgba(11,11,12,0.40)"
                ),
                opsDark: ColorRamp(
                    bg: "#0A0A0B", bgRaised: "#111112", surface: "#18181A", surface2: "#232326",
                    line: "rgba(255,255,255,0.10)", ink: "#F5F5F3", ink2: "#A3A3A9", ink3: "#5C5C62",
                    success: "#68E78E", warning: "#F5A524", danger: "#FF5A5F", info: "#6EA8FF",
                    glassFill: "rgba(255,255,255,0.10)", glassEdge: "rgba(255,255,255,0.14)", scrim: "rgba(0,0,0,0.60)"
                )
            )
        )
    }()
}

/// Application typography scale (Y-01..Y-15):
/// One family (Urbanist), max 3 weights (Regular 400, Medium 500, Semibold 600), plus Light 300 at 32px+ only.
/// Sentence case everywhere, zero bold (700+).
enum DCFTypography {
    private static func urbanist(_ size: CGFloat, weight: Font.Weight) -> Font {
        let family = "UrbanistRoman-Regular"
        if UIFont(name: family, size: size) != nil {
            return .custom(family, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .default)
    }

    static var pageTitle: Font { urbanist(24, weight: .medium) }
    static var cardTitle: Font { urbanist(16, weight: .medium) }
    static var body: Font { urbanist(14, weight: .regular) }
    static var label: Font { urbanist(12, weight: .regular) }
    static var labelMedium: Font { urbanist(12, weight: .medium) }
    static var buttonLabel: Font { urbanist(16, weight: .medium) }
    static var cardNumeral: Font { urbanist(36, weight: .regular) }
    static var heroNumeral: Font { urbanist(56, weight: .light) }
    static var heroUnit: Font { urbanist(22, weight: .regular) }
    static var monoCaption: Font { .system(size: 12, weight: .regular, design: .monospaced) }
}

/// 8px base unit, Compact density for Operations Dashboards (L-01..L-14)
enum DCFSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let outerMargin: CGFloat = 20
    static let touchTargetMin: CGFloat = 44
}

/// Tight radius scale for dense tools & operations dashboards (S-01..S-07)
enum DCFRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let pill: CGFloat = 999
    static let borderWidth: CGFloat = 1
}

/// Motion curves (M-01..M-12): cubic-bezier(0.22, 1, 0.36, 1)
enum DCFMotion {
    static func fast(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.18)
    }
    static func base(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.40)
    }
    static func slow(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.70)
    }
}

private extension Color {
    init(dcfString: String) {
        let trimmed = dcfString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            let hex = String(trimmed.dropFirst())
            var intVal: UInt64 = 0
            Scanner(string: hex).scanHexInt64(&intVal)
            let r = Double((intVal >> 16) & 0xFF) / 255.0
            let g = Double((intVal >> 8) & 0xFF) / 255.0
            let b = Double(intVal & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b)
        } else if trimmed.hasPrefix("rgba("), trimmed.hasSuffix(")") {
            let inner = trimmed.dropFirst(5).dropLast()
            let parts = inner.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
            if parts.count == 4 {
                self.init(red: parts[0] / 255.0, green: parts[1] / 255.0, blue: parts[2] / 255.0, opacity: parts[3])
            } else {
                self.init(white: 0.5)
            }
        } else {
            self.init(white: 0.5)
        }
    }
}
