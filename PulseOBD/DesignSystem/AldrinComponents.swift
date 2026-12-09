import SwiftUI
import UIKit

/// Tactile haptics for buttery physical responsiveness across dock tabs, pills, and replay steps.
@MainActor
enum AldrinHaptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)

    static func select() {
        selection.selectionChanged()
    }

    static func tap() {
        light.impactOccurred()
    }

    static func tick() {
        soft.impactOccurred(intensity: 0.65)
    }
}

extension View {
    /// Smoothly morphs numeric text transitions on iOS 17+ while staying iOS 16 compatible.
    @ViewBuilder
    func aldrinNumericTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText())
        } else {
            self
        }
    }

    /// Smooth `a-rise` entrance aligned with `cubic-bezier(0.22, 1, 0.36, 1)`.
    func aldrinRise(delay: Double = 0) -> some View {
        modifier(AldrinRiseModifier(delay: delay))
    }
}

private struct AldrinRiseModifier: ViewModifier {
    let delay: Double
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: (appeared || reduceMotion) ? 0 : 10)
            .onAppear {
                let anim = reduceMotion
                    ? Animation.easeOut(duration: 0.15)
                    : Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.42).delay(delay)
                withAnimation(anim) {
                    appeared = true
                }
            }
    }
}

/// Breathing status dot (`a-pulse`) for live/recording badges.
struct AldrinPulseDot: View {
    let color: Color
    var size: CGFloat = 7
    var isAnimating: Bool = true

    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isAnimating && !reduceMotion {
                Circle()
                    .fill(color.opacity(0.35))
                    .frame(width: size * 2.2, height: size * 2.2)
                    .scaleEffect(pulsing ? 1.25 : 0.75)
                    .opacity(pulsing ? 0.0 : 0.8)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .onAppear {
            guard isAnimating && !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

/// Slow diagonal light band crossing the hero Mesh Card (`a-sweep`), suppressed when Reduce Motion is enabled.
struct AldrinSweepOverlay: View {
    @State private var offsetX: CGFloat = -1.2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if !reduceMotion {
                LinearGradient(
                    colors: [.clear, Color.white.opacity(0.08), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: geo.size.width * 0.48)
                .rotationEffect(.degrees(18))
                .offset(x: offsetX * geo.size.width)
                .allowsHitTesting(false)
                .onAppear {
                    withAnimation(.easeInOut(duration: 4.2).repeatForever(autoreverses: false)) {
                        offsetX = 1.6
                    }
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

/// Dot-matrix treatment (`a-dots`) for the one hero instrument numeral per view (>= 48pt).
struct DotMatrixText: View {
    let text: String
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        let pitch = max(3.0, fontSize * 0.062)
        let dotRadius = max(1.05, fontSize * 0.022)

        Text(text)
            .font(DCFTypography.urbanist(fontSize, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .aldrinNumericTransition()
            .mask {
                Canvas { context, size in
                    let cols = Int(ceil(size.width / pitch)) + 1
                    let rows = Int(ceil(size.height / pitch)) + 1
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let cx = (CGFloat(c) + 0.5) * pitch
                            let cy = (CGFloat(r) + 0.5) * pitch
                            let rect = CGRect(
                                x: cx - dotRadius,
                                y: cy - dotRadius,
                                width: dotRadius * 2,
                                height: dotRadius * 2
                            )
                            context.fill(Path(ellipseIn: rect), with: .color(.black))
                        }
                    }
                }
            }
    }
}

/// Unboxed header band (`a-band`) placed directly on the ground with mixed-weight title + two-tone context line.
struct AldrinHeaderBand: View {
    let lightLead: String
    let heavyFocus: String
    let contextDim: String
    let contextBright: String
    let palette: DCFPalette

    var body: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
            (
                Text(lightLead)
                    .font(DCFTypography.urbanist(30, weight: .ultraLight))
                    .foregroundColor(palette.ink2)
                + Text(lightLead.isEmpty ? "" : " ")
                + Text(heavyFocus)
                    .font(DCFTypography.urbanist(30, weight: .semibold))
                    .foregroundColor(palette.ink)
            )
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            (
                Text(contextDim)
                    .foregroundColor(palette.ink2)
                + Text(contextDim.isEmpty || contextBright.isEmpty ? "" : " ")
                + Text(contextBright)
                    .foregroundColor(palette.ink)
            )
            .font(DCFTypography.appBody)
            .lineLimit(2)
        }
    }
}

/// Solid borderless plate (`a-surface`): zero stroke, zero shadow; separation comes purely from surface step.
struct AldrinPlate<Content: View>: View {
    let palette: DCFPalette
    var cornerRadius: CGFloat = DCFRadius.md
    var padding: CGFloat = DCFSpacing.cardPad
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Tray (`a-tray`): quiet raised container grouping unequal plates with 8px gaps (`bgRaised`).
struct AldrinTray<Content: View>: View {
    let palette: DCFPalette
    var cornerRadius: CGFloat = DCFRadius.lg
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: DCFSpacing.xs) {
            content()
        }
        .padding(DCFSpacing.xs)
        .background(palette.bgRaised, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Smooth sliding capsule pill switcher (`matchedGeometryEffect` + haptics) replacing flat iOS segmented controls.
struct AldrinSegmentedPills<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    let palette: DCFPalette

    @Namespace private var pillNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: DCFSpacing.xxs) {
            ForEach(options) { opt in
                let isSelected = opt == selection
                Button {
                    guard selection != opt else { return }
                    AldrinHaptics.select()
                    withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                        selection = opt
                    }
                } label: {
                    Text(label(opt))
                        .font(DCFTypography.appBody)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .padding(.horizontal, DCFSpacing.xs)
                        .foregroundStyle(isSelected ? palette.onAction : palette.ink2)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.action)
                                    .matchedGeometryEffect(id: "aldrinActivePill", in: pillNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(minHeight: DCFSpacing.touchTargetMin)
        .background(palette.surface, in: Capsule())
    }
}

/// Mesh card (`a-mesh`): the ONE signal colour field per view, keeping text in the near-black top-left safe zone.
struct AldrinMeshBackground: View {
    let palette: DCFPalette
    var isDanger: Bool = false

    private var colorA: Color { isDanger ? palette.danger : palette.signal }
    private var colorB: Color { isDanger ? palette.warning : palette.signal2 }

    var body: some View {
        let baseDark = Color(dcfString: "#0b0d10")
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [baseDark, colorA.opacity(0.62), colorB.opacity(0.75)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [baseDark, baseDark.opacity(0.92), .clear],
                    center: UnitPoint(x: 0.14, y: 0.10),
                    startRadius: 10,
                    endRadius: max(geo.size.width, geo.size.height) * 0.85
                )

                RadialGradient(
                    colors: [colorB.opacity(0.68), .clear],
                    center: UnitPoint(x: 0.92, y: 0.96),
                    startRadius: 4,
                    endRadius: geo.size.width * 0.55
                )

                RadialGradient(
                    colors: [Color.white.opacity(0.22), .clear],
                    center: UnitPoint(x: 0.98, y: 0.02),
                    startRadius: 2,
                    endRadius: geo.size.width * 0.42
                )

                AldrinSweepOverlay()
            }
        }
    }
}

/// Speedometer-style 240° dial instrument (`a-dial`) with 50 radial tick marks, thin 2px arc,
/// fading needle with signal-lit circle tip & halo, and open center readout.
struct AldrinDial: View {
    let progress: Double
    let valueWhole: String
    let valueFraction: String
    let unit: String
    let minLabel: String
    let midLabel: String
    let maxLabel: String
    let footerLabel: String?
    let palette: DCFPalette
    var onMesh: Bool = false

    private let startDeg: Double = 150
    private let sweepDeg: Double = 240

    private var clamped: Double { min(1, max(0, progress)) }
    private var activeColor: Color { onMesh ? palette.signal : palette.signalMark }
    private var trackColor: Color { onMesh ? Color.white.opacity(0.18) : palette.line }
    private var labelColor: Color { onMesh ? Color.white.opacity(0.70) : palette.ink2 }
    private var primaryColor: Color { onMesh ? Color.white : palette.ink }

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height * 0.54)
                let radius = min(size.width, size.height) * 0.45

                for i in 0...50 {
                    let frac = Double(i) / 50.0
                    let deg = startDeg + frac * sweepDeg
                    let rad = deg * .pi / 180.0
                    let isMajor = (i % 10 == 0)
                    let outerR = radius
                    let innerR = radius - (isMajor ? 10 : 5)

                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
                    tick.addLine(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))
                    ctx.stroke(
                        tick,
                        with: .color(isMajor ? labelColor : trackColor),
                        lineWidth: isMajor ? 1.4 : 0.9
                    )
                }

                let arcR = radius - 16
                var trackPath = Path()
                trackPath.addArc(
                    center: center,
                    radius: arcR,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(startDeg + sweepDeg),
                    clockwise: false
                )
                ctx.stroke(trackPath, with: .color(trackColor), style: StrokeStyle(lineWidth: 1, lineCap: .round))

                var valPath = Path()
                valPath.addArc(
                    center: center,
                    radius: arcR,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(startDeg + sweepDeg * clamped),
                    clockwise: false
                )
                ctx.stroke(valPath, with: .color(activeColor), style: StrokeStyle(lineWidth: 2, lineCap: .round))

                let needleDeg = startDeg + sweepDeg * clamped
                let needleRad = needleDeg * .pi / 180.0
                let tip = CGPoint(x: center.x + cos(needleRad) * arcR, y: center.y + sin(needleRad) * arcR)
                let tail = CGPoint(x: center.x + cos(needleRad) * (arcR * 0.46), y: center.y + sin(needleRad) * (arcR * 0.46))

                var needle = Path()
                needle.move(to: tail)
                needle.addLine(to: tip)
                ctx.stroke(needle, with: .color(activeColor.opacity(0.65)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

                let haloRect = CGRect(x: tip.x - 7, y: tip.y - 7, width: 14, height: 14)
                ctx.fill(Path(ellipseIn: haloRect), with: .color(palette.signalTint))

                let dotRect = CGRect(x: tip.x - 4, y: tip.y - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(onMesh ? Color(dcfString: "#0b0d10") : palette.surface))
                ctx.stroke(Path(ellipseIn: dotRect), with: .color(activeColor), lineWidth: 2)
            }

            VStack(spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(valueWhole)
                        .font(DCFTypography.urbanist(38, weight: .ultraLight))
                        .monospacedDigit()
                        .foregroundStyle(primaryColor)
                        .aldrinNumericTransition()
                    if !valueFraction.isEmpty {
                        Text(valueFraction)
                            .font(DCFTypography.urbanist(15, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(labelColor)
                    }
                }
                Text(unit)
                    .font(DCFTypography.label)
                    .foregroundStyle(labelColor)
                if let footerLabel {
                    Text(footerLabel)
                        .font(DCFTypography.label)
                        .foregroundStyle(labelColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 1)
                }
            }
            .offset(y: -2)

            VStack {
                Text(midLabel)
                    .font(DCFTypography.label)
                    .foregroundStyle(labelColor)
                    .padding(.top, 24)
                Spacer()
                HStack {
                    Text(minLabel)
                    Spacer()
                    Text(maxLabel)
                }
                .font(DCFTypography.label)
                .foregroundStyle(labelColor)
                .padding(.horizontal, 14)
                .padding(.bottom, 2)
            }
        }
    }
}

/// Floating glass pill mobile dock (`a-dock--float`): icons only, matched-geometry active circle, haptics.
struct AldrinMobileDock: View {
    struct Item: Identifiable {
        let id: Int
        let systemName: String
        let accessibilityTitle: String
        let statusTone: StatusTone?

        enum StatusTone { case signal, danger }
    }

    let items: [Item]
    @Binding var selectedIndex: Int
    let palette: DCFPalette

    @Namespace private var dockNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: DCFSpacing.xxs) {
            ForEach(items) { item in
                let isSelected = item.id == selectedIndex
                Button {
                    guard selectedIndex != item.id else { return }
                    AldrinHaptics.select()
                    withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                        selectedIndex = item.id
                    }
                } label: {
                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(palette.action)
                                .matchedGeometryEffect(id: "dockSelectionOrb", in: dockNS)
                                .shadow(color: palette.scrim.opacity(0.65), radius: 12, y: 6)
                        } else {
                            Circle()
                                .fill(palette.glassFill)
                        }

                        Image(systemName: item.systemName)
                            .font(.system(size: isSelected ? 22 : 18, weight: .regular))
                            .foregroundStyle(isSelected ? palette.onAction : palette.ink)
                            .offset(y: (!isSelected && item.statusTone != nil) ? -3 : 0)
                    }
                    .overlay(alignment: .bottom) {
                        if !isSelected, let tone = item.statusTone {
                            Circle()
                                .fill(tone == .danger ? palette.danger : palette.signalMark)
                                .frame(width: 6, height: 6)
                                .padding(.bottom, 5)
                        }
                    }
                    .frame(width: isSelected ? 64 : 44, height: isSelected ? 64 : 44)
                }
                .buttonStyle(.plain)
                .padding(.vertical, isSelected ? -6 : 0)
                .accessibilityLabel(item.accessibilityTitle)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 56)
        .background(.ultraThinMaterial, in: Capsule())
        .background(palette.glassSmoke, in: Capsule())
        .overlay(
            Capsule()
                .stroke(palette.glassEdge.opacity(palette.isDark ? 0.28 : 0.90), lineWidth: 0.75)
                .mask(
                    LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center)
                )
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.75 : 0.18), radius: 22, y: 12)
    }
}

/// Official AJ Monogram (`a-monogram`) rendered with exact stroke path & signal dot from `Mark/README.md`.
struct AJMonogramView: View {
    let palette: DCFPalette
    var size: CGFloat = 28

    var body: some View {
        Canvas { ctx, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 240.0
            var path = Path()
            path.move(to: CGPoint(x: 62, y: 170))
            path.addLine(to: CGPoint(x: 112, y: 58))
            path.addLine(to: CGPoint(x: 150, y: 142))
            path.addLine(to: CGPoint(x: 150, y: 164))
            path.addQuadCurve(to: CGPoint(x: 118, y: 196), control: CGPoint(x: 150, y: 196))
            path.addLine(to: CGPoint(x: 102, y: 196))

            let tx = CGAffineTransform(translationX: 14 * scale, y: -7 * scale)
                .scaledBy(x: scale, y: scale)
            let transformed = path.applying(tx)
            ctx.stroke(
                transformed,
                with: .color(palette.ink),
                style: StrokeStyle(lineWidth: 20 * scale, lineCap: .round, lineJoin: .round)
            )

            let cx = (112 + 14) * scale
            let cy = (134 - 7) * scale
            let r = 12 * scale
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                with: .color(palette.signalMark)
            )
        }
        .frame(width: size, height: size)
        .padding(size * 0.25)
        .accessibilityLabel("Aldrin Joseph monogram")
    }
}
