import SwiftUI
import UIKit

enum DCFAppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case opsDark = "Ops Dark"
    case calmLight = "Calm Light"

    var id: String { rawValue }
    var colorScheme: ColorScheme { self == .opsDark ? .dark : .light }
    var displayName: String { self == .opsDark ? "Night" : "Day" }
}

enum AldrinSignal: String, Codable, CaseIterable, Identifiable, Sendable {
    case lime = "Lime"
    case orange = "Orange"
    case ion = "Ion"
    case mint = "Mint"
    case lilac = "Lilac"
    case magenta = "Magenta"

    var id: String { rawValue }

    func resolved(isDark: Bool) -> (signal: Color, partner: Color, mark: Color, tint: Color) {
        switch self {
        case .lime:
            let sig = Color(dcfString: "#d4f23a")
            let partner = Color(dcfString: "#5ee6a8")
            let mark = isDark ? sig : Color(dcfString: "#839624")
            let tint = sig.opacity(isDark ? 0.16 : 0.22)
            return (sig, partner, mark, tint)
        case .orange:
            let sig = Color(dcfString: "#ff7a3d")
            let partner = Color(dcfString: "#e0218a")
            let mark = isDark ? sig : Color(dcfString: "#c24e1b")
            let tint = sig.opacity(0.16)
            return (sig, partner, mark, tint)
        case .ion:
            let sig = Color(dcfString: isDark ? "#3db4ff" : "#1e9bf0")
            let partner = Color(dcfString: isDark ? "#b38cf5" : "#8e5ff0")
            return (sig, partner, sig, sig.opacity(isDark ? 0.16 : 0.12))
        case .mint:
            let sig = Color(dcfString: isDark ? "#5ee6a8" : "#22b87a")
            let partner = Color(dcfString: isDark ? "#3db4ff" : "#1e9bf0")
            let mark = isDark ? sig : Color(dcfString: "#15724c")
            return (sig, partner, mark, sig.opacity(0.16))
        case .lilac:
            let sig = Color(dcfString: isDark ? "#b38cf5" : "#8e5ff0")
            let partner = Color(dcfString: isDark ? "#3db4ff" : "#1e9bf0")
            return (sig, partner, sig, sig.opacity(0.16))
        case .magenta:
            let sig = Color(dcfString: "#e0218a")
            let partner = Color(dcfString: "#ff7a3d")
            return (sig, partner, sig, sig.opacity(0.14))
        }
    }
}

struct DCFPalette: Sendable {
    let isDark: Bool
    let bg: Color
    let bgRaised: Color
    let surface: Color
    let surface2: Color
    let line: Color
    let ink: Color
    let ink2: Color
    let ink3: Color
    let action: Color
    let onAction: Color
    let signal: Color
    let signal2: Color
    let signalMark: Color
    let signalTint: Color
    let onSignal: Color
    let accent: Color
    let onAccent: Color
    let success: Color
    let warning: Color
    let danger: Color
    let dangerTint: Color
    let info: Color
    let glassFill: Color
    let glassWell: Color
    let glassSmoke: Color
    let glassEdge: Color
    let sceneLine: Color
    let sceneDim: Color
    let scrim: Color

    static func palette(
        for mode: DCFAppearanceMode,
        signalChoice: AldrinSignal = .lime,
        themeFile: DCFThemeDocument = .loaded
    ) -> DCFPalette {
        let isDark = (mode == .opsDark)
        let ramp = isDark ? themeFile.color.opsDark : themeFile.color.calmLight
        let resolvedSig = signalChoice.resolved(isDark: isDark)

        let actionColor = Color(dcfString: ramp.action)
        let onActionColor = Color(dcfString: ramp.onAction)
        let dangerColor = Color(dcfString: ramp.danger)

        return DCFPalette(
            isDark: isDark,
            bg: Color(dcfString: ramp.bg),
            bgRaised: Color(dcfString: ramp.bgRaised),
            surface: Color(dcfString: ramp.surface),
            surface2: Color(dcfString: ramp.surface2),
            line: Color(dcfString: ramp.line),
            ink: Color(dcfString: ramp.ink),
            ink2: Color(dcfString: ramp.ink2),
            ink3: Color(dcfString: ramp.ink3),
            action: actionColor,
            onAction: onActionColor,
            signal: resolvedSig.signal,
            signal2: resolvedSig.partner,
            signalMark: resolvedSig.mark,
            signalTint: resolvedSig.tint,
            onSignal: Color(dcfString: "#0b0b0c"),
            accent: resolvedSig.mark,
            onAccent: Color(dcfString: "#0b0b0c"),
            success: Color(dcfString: ramp.success),
            warning: Color(dcfString: ramp.warning),
            danger: dangerColor,
            dangerTint: dangerColor.opacity(isDark ? 0.14 : 0.08),
            info: Color(dcfString: ramp.info),
            glassFill: Color(dcfString: ramp.glassFill),
            glassWell: Color(dcfString: ramp.glassWell),
            glassSmoke: Color(dcfString: ramp.glassSmoke),
            glassEdge: Color(dcfString: ramp.glassEdge),
            sceneLine: Color(dcfString: ramp.sceneLine),
            sceneDim: Color(dcfString: ramp.sceneDim),
            scrim: Color(dcfString: ramp.scrim)
        )
    }
}

struct DCFThemeDocument: Decodable, Sendable {
    struct ThemeBlock: Decodable, Sendable {
        let name: String
        let mode: String
        let defaultTheme: String
        let defaultSignal: String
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
        let action: String
        let onAction: String
        let success: String
        let warning: String
        let danger: String
        let info: String
        let glassFill: String
        let glassWell: String
        let glassSmoke: String
        let glassEdge: String
        let sceneLine: String
        let sceneDim: String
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
            theme: ThemeBlock(name: "PulseOBD · Aldrin Design System", mode: "instrument", defaultTheme: "dark", defaultSignal: "lime", fontFamily: "Urbanist"),
            color: ColorBlock(
                calmLight: ColorRamp(
                    bg: "#e7e8ea", bgRaised: "#eff0f1", surface: "#ffffff", surface2: "#f2f2f3",
                    line: "rgba(11,11,12,0.09)", ink: "#0b0b0c", ink2: "#5d5d63", ink3: "#a9a9ae",
                    action: "#0b0b0c", onAction: "#ffffff",
                    success: "#1f9d57", warning: "#b7791f", danger: "#d93036", info: "#2563eb",
                    glassFill: "rgba(11,11,12,0.05)", glassWell: "rgba(11,11,12,0.07)",
                    glassSmoke: "rgba(255,255,255,0.62)", glassEdge: "#ffffff",
                    sceneLine: "rgba(11,11,12,0.36)", sceneDim: "rgba(11,11,12,0.12)", scrim: "rgba(11,11,12,0.24)"
                ),
                opsDark: ColorRamp(
                    bg: "#000000", bgRaised: "#0c0c0d", surface: "#141416", surface2: "#1e1e21",
                    line: "rgba(255,255,255,0.10)", ink: "#f4f4f2", ink2: "#a4a4aa", ink3: "#5e5e64",
                    action: "#f4f4f2", onAction: "#0b0b0c",
                    success: "#68e78e", warning: "#f5a524", danger: "#ff5a5f", info: "#6ea8ff",
                    glassFill: "rgba(255,255,255,0.07)", glassWell: "rgba(0,0,0,0.30)",
                    glassSmoke: "rgba(18,19,21,0.55)", glassEdge: "rgba(255,255,255,0.30)",
                    sceneLine: "rgba(236,240,244,0.36)", sceneDim: "rgba(236,240,244,0.13)", scrim: "rgba(0,0,0,0.60)"
                )
            )
        )
    }()
}

/// Aldrin's Design System Typography Scale:
/// Urbanist 200-500 (600 only for small controls, dot-matrix numerals, and mixed-weight headline accents).
/// Sentence case everywhere; zero letterspaced capitals; zero bold 700+.
enum DCFTypography {
    static func urbanist(_ size: CGFloat, weight: Font.Weight) -> Font {
        let family = "UrbanistRoman-Regular"
        if UIFont(name: family, size: size) != nil {
            return .custom(family, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .default)
    }

    static var headline: Font { urbanist(36, weight: .light) }
    static var pageTitle: Font { urbanist(28, weight: .regular) }
    static var title: Font { urbanist(24, weight: .regular) }
    static var insight: Font { urbanist(20, weight: .light) }
    static var cardTitle: Font { urbanist(16, weight: .medium) }
    static var body: Font { urbanist(16, weight: .regular) }
    static var appBody: Font { urbanist(14, weight: .regular) }
    static var rowNumeral: Font { urbanist(18, weight: .regular) }
    static var label: Font { urbanist(12, weight: .medium) }
    static var labelMedium: Font { urbanist(12, weight: .medium) }
    static var buttonLabel: Font { urbanist(15, weight: .semibold) }
    static var cardNumeral: Font { urbanist(40, weight: .light) }
    static var heroNumeral: Font { urbanist(76, weight: .ultraLight) }
    static var heroUnit: Font { urbanist(18, weight: .regular) }
    static var monoCaption: Font { .system(size: 12, weight: .regular, design: .monospaced) }
}

/// 8px base grid with Instrument Mode mobile gutters (`16px` gutter, `24px` card padding, `44px` min target).
enum DCFSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let cardPad: CGFloat = 24
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let outerMargin: CGFloat = 16
    static let dockClearance: CGFloat = 96
    static let touchTargetMin: CGFloat = 44
}

/// Aldrin's Design System Radius Scale (`xs 8`, `sm 16`, `md 28`, `lg 40`, `pill 999`).
enum DCFRadius {
    static let xs: CGFloat = 8
    static let sm: CGFloat = 16
    static let nestedInTray: CGFloat = 32
    static let md: CGFloat = 28
    static let lg: CGFloat = 40
    static let pill: CGFloat = 999
    static let borderWidth: CGFloat = 1
}

/// Easing: cubic-bezier(0.22, 1, 0.36, 1) — fast 180ms, base 400ms, slow 700ms.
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

extension Color {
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
