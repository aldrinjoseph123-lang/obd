import SwiftUI

/// Neutral borderless instrument plate (`a-surface`, `radius-md`) or hero mesh tile.
/// No card borders, no axes/grids: thin 1-2px instrument tracks, printed end labels, one signal mark max.
struct GaugeCard: View {
    let widget: DashboardWidget
    let sensor: OBDSensor
    let rawValue: Double?
    let peakValue: Double?
    let history: [Double]
    let unitSystem: UnitSystem
    let palette: DCFPalette
    let smoothGauges: Bool
    let isCustomising: Bool
    var highlightSignal: Bool = false
    var useMeshSurface: Bool = false
    var cornerRadius: CGFloat = DCFRadius.md
    var onDrillDown: (() -> Void)? = nil
    var onEdit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var range: ClosedRange<Double> { sensor.displayRange(unitSystem) }
    private var displayValue: Double? { rawValue.map { sensor.displayValue($0, unitSystem: unitSystem) } }
    private var displayPeak: Double? { peakValue.map { sensor.displayValue($0, unitSystem: unitSystem) } }

    private var normalizedProgress: Double {
        guard let v = displayValue else { return 0 }
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1, max(0, (v - range.lowerBound) / span))
    }

    private enum StatusLevel { case normal, caution, critical }

    private var statusLevel: StatusLevel {
        guard let raw = rawValue else { return .normal }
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
            if useMeshSurface { return palette.signal }
            return highlightSignal ? palette.signalMark : palette.ink
        }
    }

    private var labelTitle: String {
        widget.customLabel?.isEmpty == false ? widget.customLabel! : sensor.shortLabel
    }

    private var unitLabel: String {
        sensor.displayUnit(unitSystem)
    }

    private var splitParts: (whole: String, fraction: String) {
        guard let v = displayValue, v.isFinite else { return ("—", "") }
        let formatted = String(format: "%.\(sensor.decimals)f", v)
        if let dotIdx = formatted.firstIndex(of: ".") {
            return (String(formatted[..<dotIdx]), String(formatted[dotIdx...]))
        }
        return (formatted, "")
    }

    private var endMinLabel: String { String(format: "%.0f", range.lowerBound) }
    private var endMaxLabel: String { String(format: "%.0f", range.upperBound) }

    var body: some View {
        let primaryInk: Color = useMeshSurface ? Color(dcfString: "#f4f4f2") : palette.ink
        let secondaryInk: Color = useMeshSurface ? Color(dcfString: "#c4c5ca") : palette.ink2
        let dimInk: Color = useMeshSurface ? Color(dcfString: "#8b8c92") : palette.ink3

        ZStack(alignment: .topTrailing) {
            Group {
                switch widget.style {
                case .heroArc:
                    heroContent(primaryInk: primaryInk, secondaryInk: secondaryInk, dimInk: dimInk)
                case .arc:
                    arcTile(primaryInk: primaryInk, secondaryInk: secondaryInk)
                case .bar:
                    barTile(primaryInk: primaryInk, secondaryInk: secondaryInk, dimInk: dimInk)
                case .number:
                    statTile(primaryInk: primaryInk, secondaryInk: secondaryInk, dimInk: dimInk)
                case .sparkline:
                    sparklineTile(primaryInk: primaryInk, secondaryInk: secondaryInk, dimInk: dimInk)
                }
            }
            .padding(useMeshSurface ? DCFSpacing.xl : DCFSpacing.cardPad)
            .frame(maxWidth: .infinity, minHeight: widget.style == .heroArc ? 236 : 148, alignment: .leading)
            .background {
                if useMeshSurface {
                    AldrinMeshBackground(palette: palette, isDanger: statusLevel == .critical)
                        .clipShape(RoundedRectangle(cornerRadius: DCFRadius.lg, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(palette.surface)
                }
            }

            if isCustomising {
                DCFIconButton(
                    systemName: "pencil",
                    accessibilityLabelText: "Edit \(labelTitle)",
                    palette: palette,
                    usesActionFill: true,
                    action: onEdit
                )
                .padding(DCFSpacing.sm)
            } else if let onDrillDown {
                DCFIconButton(
                    systemName: "arrow.up.right",
                    accessibilityLabelText: "Open \(labelTitle) details",
                    palette: palette,
                    usesActionFill: useMeshSurface,
                    action: onDrillDown
                )
                .padding(DCFSpacing.md)
            }
        }
        .animation(smoothGauges ? DCFMotion.fast(reduceMotion: reduceMotion) : nil, value: normalizedProgress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sensor.name)
        .accessibilityValue("\(splitParts.whole)\(splitParts.fraction) \(unitLabel)")
    }

    // MARK: - Hero Metric Card (`a-mesh.a-k-hero` + `DotMatrixText`)

    private func heroContent(primaryInk: Color, secondaryInk: Color, dimInk: Color) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            HStack(spacing: DCFSpacing.xs) {
                Circle()
                    .fill(markColor)
                    .frame(width: 7, height: 7)
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(secondaryInk)
                Spacer()
                if statusLevel != .normal {
                    DiagnosticBadge(
                        title: statusLevel == .critical ? "Critical" : "Caution",
                        icon: statusLevel == .critical ? "exclamationmark.octagon" : "exclamationmark.triangle",
                        color: markColor,
                        foregroundColor: primaryInk
                    )
                    .padding(.trailing, (isCustomising || onDrillDown != nil) ? 44 : 0)
                } else if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(unitLabel)")
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(secondaryInk)
                        .padding(.trailing, (isCustomising || onDrillDown != nil) ? 48 : 0)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if useMeshSurface, displayValue != nil {
                    DotMatrixText(
                        text: splitParts.whole,
                        fontSize: 72,
                        color: statusLevel == .critical ? palette.danger : primaryInk
                    )
                    .aldrinNumericTransition()
                } else {
                    Text(splitParts.whole)
                        .font(DCFTypography.heroNumeral)
                        .monospacedDigit()
                        .foregroundStyle(statusLevel == .normal ? primaryInk : markColor)
                        .opacity(displayValue == nil ? 0.55 : 1.0)
                        .aldrinNumericTransition()
                }

                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.urbanist(24, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(primaryInk.opacity(0.60))
                }
                if !unitLabel.isEmpty {
                    Text(" \(unitLabel)")
                        .font(DCFTypography.heroUnit)
                        .foregroundStyle(secondaryInk)
                }
            }

            // Instrument strip inside dark seat (a-k-hero__seat)
            VStack(spacing: 4) {
                if history.count >= 2 {
                    HeroSparklineSeat(
                        values: history.map { sensor.displayValue($0, unitSystem: unitSystem) },
                        range: range,
                        lineColor: primaryInk,
                        highlightColor: markColor
                    )
                    .frame(height: 44)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(useMeshSurface ? 0.14 : 0.08)).frame(height: 2)
                            Capsule()
                                .fill(markColor)
                                .frame(width: max(6, geo.size.width * normalizedProgress), height: 3)
                        }
                    }
                    .frame(height: 10)
                }

                HStack {
                    Text(endMinLabel)
                    Spacer()
                    Text(endMaxLabel)
                }
                .font(DCFTypography.label)
                .foregroundStyle(dimInk)
            }
            .padding(DCFSpacing.sm)
            .background(
                useMeshSurface ? Color.black.opacity(0.34) : palette.glassWell,
                in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous)
            )
        }
    }

    // MARK: - Thin Arc Plate (`a-arc`)

    private func arcTile(primaryInk: Color, secondaryInk: Color) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(secondaryInk)
                Spacer()
                if statusLevel != .normal {
                    Circle().fill(markColor).frame(width: 7, height: 7)
                }
            }

            Spacer(minLength: 0)

            ZStack(alignment: .bottom) {
                ZStack {
                    ThinArcShape(startAngle: .degrees(180), endAngle: .degrees(360))
                        .stroke(palette.line, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    ThinArcShape(startAngle: .degrees(180), endAngle: .degrees(180 + 180 * normalizedProgress))
                        .stroke(markColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                .frame(width: 108, height: 108)
                .offset(y: 44)
                .frame(width: 112, height: 64, alignment: .top)
                .clipped()

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(splitParts.whole)
                        .font(DCFTypography.cardNumeral)
                        .monospacedDigit()
                        .foregroundStyle(primaryInk)
                        .aldrinNumericTransition()
                    if !splitParts.fraction.isEmpty {
                        Text(splitParts.fraction)
                            .font(DCFTypography.rowNumeral)
                            .monospacedDigit()
                            .foregroundStyle(primaryInk.opacity(0.60))
                    }
                    Text(" \(unitLabel)")
                        .font(DCFTypography.label)
                        .foregroundStyle(secondaryInk)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            HStack {
                Text(endMinLabel)
                Spacer()
                Text(endMaxLabel)
            }
            .font(DCFTypography.label)
            .foregroundStyle(palette.ink3)
        }
    }

    // MARK: - Thin Readout Bar (`a-readout`)

    private func barTile(primaryInk: Color, secondaryInk: Color, dimInk: Color) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(secondaryInk)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(dimInk)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(splitParts.whole)
                    .font(DCFTypography.cardNumeral)
                    .monospacedDigit()
                    .foregroundStyle(primaryInk)
                    .aldrinNumericTransition()
                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.rowNumeral)
                        .foregroundStyle(primaryInk.opacity(0.60))
                }
                Text(" \(unitLabel)")
                    .font(DCFTypography.label)
                    .foregroundStyle(secondaryInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.line).frame(height: 1.5)
                    Capsule()
                        .fill(markColor)
                        .frame(width: max(4, geo.size.width * normalizedProgress), height: 2.5)
                }
            }
            .frame(height: 6)

            HStack {
                Text(endMinLabel)
                Spacer()
                Text(endMaxLabel)
            }
            .font(DCFTypography.label)
            .foregroundStyle(dimInk)
        }
    }

    // MARK: - Stat Plate (`a-k-stat`)

    private func statTile(primaryInk: Color, secondaryInk: Color, dimInk: Color) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(secondaryInk)
                Spacer()
                if statusLevel != .normal {
                    Circle().fill(markColor).frame(width: 7, height: 7)
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(splitParts.whole)
                    .font(DCFTypography.cardNumeral)
                    .monospacedDigit()
                    .foregroundStyle(statusLevel == .normal ? primaryInk : markColor)
                    .aldrinNumericTransition()
                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.rowNumeral)
                        .foregroundStyle(primaryInk.opacity(0.60))
                }
                if !unitLabel.isEmpty {
                    Text(" \(unitLabel)")
                        .font(DCFTypography.label)
                        .foregroundStyle(secondaryInk)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(palette.line).frame(height: 1)
                    Circle()
                        .fill(markColor)
                        .frame(width: 6, height: 6)
                        .offset(x: max(0, min(geo.size.width - 6, (geo.size.width - 6) * normalizedProgress)))
                }
            }
            .frame(height: 8)

            HStack {
                Text(endMinLabel)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(String(format: "%.\(sensor.decimals)f", peak))")
                } else {
                    Text(endMaxLabel)
                }
            }
            .font(DCFTypography.label)
            .foregroundStyle(dimInk)
        }
    }

    // MARK: - Thin Sparkline Plate (`1.5px` stroke, no axes, value beside graphic)

    private func sparklineTile(primaryInk: Color, secondaryInk: Color, dimInk: Color) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(secondaryInk)
                Spacer()
                Text("\(splitParts.whole)\(splitParts.fraction) \(unitLabel)")
                    .font(DCFTypography.rowNumeral)
                    .monospacedDigit()
                    .foregroundStyle(primaryInk)
            }

            HeroSparklineSeat(
                values: history.map { sensor.displayValue($0, unitSystem: unitSystem) },
                range: range,
                lineColor: primaryInk,
                highlightColor: markColor
            )
            .frame(height: 52)

            HStack {
                Text(endMinLabel)
                Spacer()
                Text(endMaxLabel)
            }
            .font(DCFTypography.label)
            .foregroundStyle(dimInk)
        }
    }
}

private struct ThinArcShape: Shape {
    var startAngle: Angle
    var endAngle: Angle

    var animatableData: Double {
        get { endAngle.degrees }
        set { endAngle = .degrees(newValue) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.maxY - 4)
        let radius = min(rect.width, rect.height * 2) / 2 - 4
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        return path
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
                .stroke(lineColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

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
