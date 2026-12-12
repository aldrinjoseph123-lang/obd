import SwiftUI

/// Frosted glass telemetry instrument tile matching PulseOBD Android (`test27`).
/// Supports Dial, Arc, Bar (continuous & N-mode segmented blocks), Digital KPI, and Sparkline Graph,
/// plus N-mode chamfered corners and inline `<` / `✎` / `>` customisation controls.
struct GaugeCard: View {
    let widget: DashboardWidget
    let sensor: OBDSensor
    let rawValue: Double?
    let peakValue: Double?
    let history: [Double]
    let unitSystem: UnitSystem
    var units: DetailedUnitPrefs? = nil
    let palette: DCFPalette
    let smoothGauges: Bool
    let isCustomising: Bool
    var isCompact: Bool = false
    var highlightSignal: Bool = false
    var useMeshSurface: Bool = false
    var cornerRadius: CGFloat = 18
    var onMoveBack: (() -> Void)? = nil
    var onMoveForward: (() -> Void)? = nil
    var onDrillDown: (() -> Void)? = nil
    var onEdit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resolvedUnits: DetailedUnitPrefs {
        units ?? (unitSystem == .us ? .allUS : .allMetric)
    }

    private var range: ClosedRange<Double> {
        let lo = sensor.displayValue(widget.customMin ?? sensor.minValue, units: resolvedUnits)
        let hi = sensor.displayValue(widget.customMax ?? sensor.maxValue, units: resolvedUnits)
        return min(lo, hi)...max(min(lo, hi) + 0.0001, hi)
    }

    private var decimals: Int {
        widget.customDecimals ?? sensor.displayDecimals(resolvedUnits)
    }

    private var displayValue: Double? { rawValue.map { sensor.displayValue($0, units: resolvedUnits) } }
    private var displayPeak: Double? { peakValue.map { sensor.displayValue($0, units: resolvedUnits) } }

    private var normalizedProgress: Double {
        guard let v = displayValue else { return 0 }
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1, max(0, (v - range.lowerBound) / span))
    }

    private var cautionFractionStart: Double? {
        if let hi = widget.limitHigh ?? sensor.cautionHigh ?? sensor.criticalHigh {
            let dh = sensor.displayValue(hi, units: resolvedUnits)
            let span = max(0.0001, range.upperBound - range.lowerBound)
            return min(1, max(0, (dh - range.lowerBound) / span))
        }
        return nil
    }

    private var cautionLowFractionEnd: Double? {
        if let lo = widget.limitLow ?? sensor.cautionLow ?? sensor.criticalLow {
            let dl = sensor.displayValue(lo, units: resolvedUnits)
            let span = max(0.0001, range.upperBound - range.lowerBound)
            return min(1, max(0, (dl - range.lowerBound) / span))
        }
        return nil
    }

    private enum StatusLevel { case normal, caution, critical }

    private var statusLevel: StatusLevel {
        guard let raw = rawValue else { return .normal }
        if let hi = widget.limitHigh, raw >= hi { return .critical }
        if let lo = widget.limitLow, raw <= lo { return .critical }
        if let ch = sensor.criticalHigh, raw >= ch { return .critical }
        if let cl = sensor.criticalLow, raw <= cl { return .critical }
        if let wh = sensor.cautionHigh, raw >= wh { return .caution }
        if let wl = sensor.cautionLow, raw <= wl { return .caution }
        return .normal
    }

    private var markColor: Color {
        switch statusLevel {
        case .critical: return palette.danger
        case .caution: return palette.warning
        case .normal:
            if let hex = widget.accentColorHex, !hex.isEmpty {
                return Color(dcfString: hex)
            }
            return highlightSignal ? palette.accent : palette.accent
        }
    }

    private var labelTitle: String {
        widget.customLabel?.isEmpty == false ? widget.customLabel! : sensor.shortLabel
    }

    private var unitLabel: String {
        sensor.displayUnit(resolvedUnits)
    }

    private var formattedValue: String {
        guard let v = displayValue, v.isFinite else { return "—" }
        return String(format: "%.\(decimals)f", v)
    }

    private var endMinLabel: String {
        formatBound(range.lowerBound)
    }

    private var endMaxLabel: String {
        formatBound(range.upperBound)
    }

    private func formatBound(_ v: Double) -> String {
        if abs(v.rounded() - v) < 0.05 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.1f", v)
    }

    private var tileMinHeight: CGFloat {
        let base: CGFloat
        switch widget.style {
        case .heroArc: base = isCompact ? 154 : 186
        case .arc: base = isCompact ? 148 : 176
        case .sparkline: base = isCompact ? 132 : 162
        case .bar: base = isCompact ? 118 : 132
        case .number: base = isCompact ? 114 : 132
        }
        return widget.spanRows > 1 ? base * 1.48 : base
    }

    var body: some View {
        let isN = palette.driveMode == .n
        let shape = PulseCardShape(isChamfered: isN, cornerRadius: cornerRadius)
        let borderColor: Color = {
            if statusLevel == .critical { return palette.danger.opacity(0.65) }
            if statusLevel == .caution { return palette.warning.opacity(0.55) }
            return palette.glassEdge
        }()

        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 8) {
                tileHeader

                Group {
                    switch widget.style {
                    case .heroArc, .arc:
                        horseshoeArcContent
                    case .bar:
                        barContent
                    case .number:
                        digitalContent
                    case .sparkline:
                        sparklineContent
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isCustomising {
                    customiseControlsRow
                }
            }
            .padding(isCompact ? 12 : 14)
            .frame(maxWidth: .infinity, minHeight: tileMinHeight, alignment: .topLeading)
            .background {
                ZStack {
                    if palette.glassBlur {
                        shape.fill(palette.isDark ? Material.ultraThinMaterial : Material.regularMaterial)
                            .opacity(palette.isDark ? 0.52 : 0.72)
                    } else {
                        shape.fill(palette.surface)
                    }
                    if statusLevel == .critical {
                        shape.fill(palette.dangerTint)
                    } else if palette.glassBlur {
                        shape.fill(palette.glassFill)
                    }
                }
            }
            .overlay(shape.stroke(borderColor, lineWidth: 0.9))
            .overlay {
                if isN {
                    nCornerAccentOverlay
                }
            }
            .clipShape(shape)
        }
        .contentShape(shape)
        .onTapGesture {
            if isCustomising {
                AldrinHaptics.tap()
                onEdit()
            } else if let onDrillDown {
                AldrinHaptics.tap()
                onDrillDown()
            }
        }
        .animation(smoothGauges ? DCFMotion.fast(reduceMotion: reduceMotion) : nil, value: normalizedProgress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sensor.name)
        .accessibilityValue("\(formattedValue) \(unitLabel)")
    }

    // MARK: - Header & N Accents

    private var tileHeader: some View {
        HStack(spacing: 4) {
            Text(labelTitle)
                .font(DCFTypography.urbanist(isCompact ? 11.5 : 13, weight: .regular))
                .foregroundStyle(palette.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            if isCustomising {
                EmptyView()
            } else if widget.style == .sparkline {
                VStack(alignment: .trailing, spacing: 2) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.ink3)
                    Text(displayValue == nil ? "—" : "\(formattedValue)\(unitLabel.isEmpty ? "" : " \(unitLabel)")")
                        .font(DCFTypography.urbanist(12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(displayValue == nil ? palette.ink3 : palette.ink)
                }
            } else {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.ink3)
            }
        }
    }

    private var nCornerAccentOverlay: some View {
        GeometryReader { geo in
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 2, y: 14))
                    p.addLine(to: CGPoint(x: 14, y: 2))
                }
                .stroke(Color(dcfString: "#1d6fe8"), style: StrokeStyle(lineWidth: 2, lineCap: .square))

                Path { p in
                    let w = geo.size.width
                    let h = geo.size.height
                    p.move(to: CGPoint(x: w - 14, y: h - 2))
                    p.addLine(to: CGPoint(x: w - 2, y: h - 14))
                }
                .stroke(Color(dcfString: "#e11d48"), style: StrokeStyle(lineWidth: 2, lineCap: .square))
            }
        }
        .allowsHitTesting(false)
    }

    private var customiseControlsRow: some View {
        HStack(spacing: 10) {
            Spacer()
            if let onMoveBack {
                customiseCircleButton(systemName: "chevron.left", label: "Move earlier", action: onMoveBack)
            }
            customiseCircleButton(systemName: "pencil", label: "Edit \(labelTitle)", action: onEdit)
            if let onMoveForward {
                customiseCircleButton(systemName: "chevron.right", label: "Move later", action: onMoveForward)
            }
        }
        .padding(.top, 2)
    }

    private func customiseCircleButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            AldrinHaptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(palette.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Style 1 & 2: Horseshoe Arc / Dial (`01-dash-n-track.png`)

    private var horseshoeArcContent: some View {
        let size: CGFloat = widget.style == .heroArc && !isCompact ? 116 : (isCompact ? 90 : 104)
        return VStack(spacing: 2) {
            Spacer(minLength: 0)
            ZStack {
                HorseshoeTrackCanvas(
                    progress: normalizedProgress,
                    hasValue: displayValue != nil,
                    cautionStart: cautionFractionStart,
                    cautionLowEnd: cautionLowFractionEnd,
                    trackColor: palette.isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.11),
                    tickColor: palette.ink3.opacity(0.55),
                    accentColor: markColor,
                    dangerColor: palette.danger,
                    showTicks: palette.driveMode != .eco || widget.style == .heroArc
                )
                .frame(width: size, height: size)

                VStack(spacing: 1) {
                    Text(formattedValue)
                        .font(DCFTypography.urbanist(displayValue == nil ? 20 : (isCompact ? 21 : 25), weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(displayValue == nil ? palette.ink3 : (statusLevel == .normal ? palette.ink : markColor))
                        .aldrinNumericTransition()
                    if displayValue != nil && !unitLabel.isEmpty {
                        Text(unitLabel)
                            .font(DCFTypography.urbanist(10.5, weight: .regular))
                            .foregroundStyle(palette.ink2)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            HStack {
                Text(endMinLabel)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("Pk \(formatBound(peak))")
                }
                Spacer()
                Text(endMaxLabel)
            }
            .font(DCFTypography.urbanist(10.5, weight: .regular))
            .monospacedDigit()
            .foregroundStyle(palette.ink3)
            .padding(.horizontal, 6)
        }
    }

    // MARK: - Style 3: Bar (`01-dash-n-track.png` / `01-dash-page7.png`)

    private var barContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formattedValue)
                    .font(DCFTypography.urbanist(displayValue == nil ? 22 : (isCompact ? 22 : 28), weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(displayValue == nil ? palette.ink3 : (statusLevel == .normal ? palette.ink : markColor))
                    .aldrinNumericTransition()
                if displayValue != nil && !unitLabel.isEmpty {
                    Text(unitLabel)
                        .font(DCFTypography.urbanist(12, weight: .regular))
                        .foregroundStyle(palette.ink2)
                }
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(formatBound(peak))")
                        .font(DCFTypography.urbanist(11, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink3)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            if palette.driveMode == .n {
                nSegmentedBar
            } else {
                continuousBar
            }
        }
    }

    private var continuousBar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.09))
                    .frame(height: 8)

                if displayValue != nil {
                    Capsule()
                        .fill(markColor)
                        .frame(width: max(8, w * normalizedProgress), height: 8)
                }

                if let cStart = cautionFractionStart {
                    Rectangle()
                        .fill(palette.danger.opacity(0.85))
                        .frame(width: 2.5, height: 14)
                        .offset(x: min(w - 3, max(0, w * cStart)))
                }
            }
        }
        .frame(height: 14)
    }

    private var nSegmentedBar: some View {
        let count = widget.span > 1 ? 30 : 20
        let lit = displayValue == nil ? 0 : Int((normalizedProgress * Double(count)).rounded(.up))
        let dangerThreshold = cautionFractionStart.map { Int(($0 * Double(count)).rounded(.down)) } ?? (count - 3)
        return HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                let isDangerTick = (i == dangerThreshold)
                let fill: Color = {
                    if isDangerTick && i >= lit {
                        return palette.danger.opacity(0.85)
                    }
                    if i < lit {
                        return i >= dangerThreshold ? palette.danger : markColor
                    }
                    return palette.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.09)
                }()
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(fill)
                    .frame(height: isDangerTick ? 16 : 11)
            }
        }
        .frame(height: 16)
    }

    // MARK: - Style 4: Digital KPI (`01-dash-n-track.png` / `01-dash-engine.png`)

    private var digitalContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formattedValue)
                    .font(DCFTypography.urbanist(displayValue == nil ? 22 : (isCompact ? 22 : 30), weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(displayValue == nil ? palette.ink3 : (statusLevel == .normal ? palette.ink : markColor))
                    .aldrinNumericTransition()
                if displayValue != nil && !unitLabel.isEmpty {
                    Text(unitLabel)
                        .font(DCFTypography.urbanist(12, weight: .regular))
                        .foregroundStyle(palette.ink2)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            if widget.showPeak, let peak = displayPeak {
                Text("Peak \(formatBound(peak))")
                    .font(DCFTypography.urbanist(10.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(palette.ink3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Style 5: Sparkline Graph (`01-dash-engine.png`)

    private var sparklineContent: some View {
        let converted = history.map { sensor.displayValue($0, units: resolvedUnits) }
        return ZStack {
            VStack(spacing: 14) {
                ForEach(0..<4, id: \.self) { _ in
                    Rectangle()
                        .fill(palette.isDark ? Color.white.opacity(0.04) : Color.black.opacity(0.05))
                        .frame(height: 1)
                }
            }

            if converted.count < 2 {
                Text("Waiting for data")
                    .font(DCFTypography.urbanist(12.5, weight: .regular))
                    .foregroundStyle(palette.ink3)
            } else {
                HeroSparklineSeat(
                    values: converted,
                    range: range,
                    lineColor: markColor,
                    highlightColor: markColor
                )
                .frame(minHeight: 54)
            }
        }
        .frame(minHeight: 62)
    }
}

private struct HorseshoeTrackCanvas: View {
    let progress: Double
    let hasValue: Bool
    let cautionStart: Double?
    let cautionLowEnd: Double?
    let trackColor: Color
    let tickColor: Color
    let accentColor: Color
    let dangerColor: Color
    let showTicks: Bool

    private let startDeg: Double = 135.0
    private let sweepDeg: Double = 270.0

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = min(size.width, size.height) * 0.42

            ctx.stroke(
                arcPath(center: center, radius: radius, from: 0, to: 1),
                with: .color(trackColor),
                style: StrokeStyle(lineWidth: 5, lineCap: .round)
            )

            if showTicks {
                drawTicks(ctx: &ctx, center: center, radius: radius)
            }

            drawCautionZones(ctx: &ctx, center: center, radius: radius)
            drawActiveArcAndNeedle(ctx: &ctx, center: center, radius: radius)
        }
    }

    private func arcPath(center: CGPoint, radius: CGFloat, from frac0: Double, to frac1: Double) -> Path {
        var p = Path()
        p.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startDeg + sweepDeg * frac0),
            endAngle: .degrees(startDeg + sweepDeg * frac1),
            clockwise: false
        )
        return p
    }

    private func polarPoint(center: CGPoint, radius: CGFloat, angleDeg: Double) -> CGPoint {
        let rad = angleDeg * .pi / 180.0
        return CGPoint(
            x: center.x + CGFloat(cos(rad)) * radius,
            y: center.y + CGFloat(sin(rad)) * radius
        )
    }

    private func drawTicks(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let tickCount = 12
        let outerR = radius - 6
        for i in 0...tickCount {
            let t = Double(i) / Double(tickCount)
            let deg = startDeg + sweepDeg * t
            let innerR = i.isMultiple(of: 2) ? outerR - 5.5 : outerR - 3
            var tick = Path()
            tick.move(to: polarPoint(center: center, radius: innerR, angleDeg: deg))
            tick.addLine(to: polarPoint(center: center, radius: outerR, angleDeg: deg))
            let width: CGFloat = i.isMultiple(of: 2) ? 1.1 : 0.75
            ctx.stroke(tick, with: .color(tickColor), lineWidth: width)
        }
    }

    private func drawCautionZones(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let style = StrokeStyle(lineWidth: 2.2, lineCap: .round)
        if let cStart = cautionStart, cStart < 0.99 {
            ctx.stroke(
                arcPath(center: center, radius: radius + 4.5, from: cStart, to: 1),
                with: .color(dangerColor.opacity(0.8)),
                style: style
            )
        }
        if let cLow = cautionLowEnd, cLow > 0.01 {
            ctx.stroke(
                arcPath(center: center, radius: radius + 4.5, from: 0, to: cLow),
                with: .color(dangerColor.opacity(0.8)),
                style: style
            )
        }
    }

    private func drawActiveArcAndNeedle(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        if hasValue {
            ctx.stroke(
                arcPath(center: center, radius: radius, from: 0, to: max(0.02, progress)),
                with: .color(accentColor),
                style: StrokeStyle(lineWidth: 5, lineCap: .round)
            )
            let deg = startDeg + sweepDeg * progress
            var needle = Path()
            needle.move(to: polarPoint(center: center, radius: radius - 7, angleDeg: deg))
            needle.addLine(to: polarPoint(center: center, radius: radius + 3, angleDeg: deg))
            ctx.stroke(needle, with: .color(accentColor), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        } else {
            var restTick = Path()
            restTick.move(to: polarPoint(center: center, radius: radius - 4, angleDeg: startDeg))
            restTick.addLine(to: polarPoint(center: center, radius: radius + 4, angleDeg: startDeg))
            ctx.stroke(restTick, with: .color(accentColor.opacity(0.70)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
    }
}

private struct HeroSparklineSeat: View {
    let values: [Double]
    let range: ClosedRange<Double>
    let lineColor: Color
    let highlightColor: Color

    var body: some View {
        GeometryReader { geo in
            let points = mappedPoints(in: geo.size)
            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for pt in points.dropFirst() {
                        path.addLine(to: pt)
                    }
                }
                .stroke(lineColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                if let last = points.last {
                    Circle()
                        .fill(highlightColor)
                        .frame(width: 6, height: 6)
                        .position(last)
                }
            }
        }
    }

    private func mappedPoints(in size: CGSize) -> [CGPoint] {
        guard values.count >= 2 else { return [] }
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return values.enumerated().map { i, v in
            let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
            let norm = min(1, max(0, (v - range.lowerBound) / span))
            let y = size.height * (1 - CGFloat(norm))
            return CGPoint(x: x, y: y)
        }
    }
}
