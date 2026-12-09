import SwiftUI

/// K-01 Hero Metric Card & K-02 Stat Tile adhering strictly to Design Control Framework:
/// - Solid `surface` on flat `bg` (D-03, D-12: no glass on data cards on flat ground, no stacked shadows)
/// - Y-11 Hero numerals: whole number in `ink`, decimals + unit in `ink3` at 40-50% of numeral size
/// - V-01..V-04: Data visualization in `ink` with `1.5px` line weight and single status/highlight color when applicable
/// - P-04 & P-07: Calm over urgency — accent/status colors appear ONLY for real status or primary action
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

    private var signalColor: Color {
        switch statusLevel {
        case .normal: return palette.ink
        case .caution: return palette.warning
        case .critical: return palette.danger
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

    var body: some View {
        let radius = widget.style == .heroArc ? DCFRadius.lg : DCFRadius.md
        ZStack(alignment: .topTrailing) {
            Group {
                switch widget.style {
                case .heroArc: heroMetricContent
                case .arc: radialArcTile
                case .bar: barTile
                case .number: statTile
                case .sparkline: sparklineTile
                }
            }
            .padding(DCFSpacing.md)
            .frame(maxWidth: .infinity, minHeight: widget.style == .heroArc ? 168 : 124, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(statusLevel == .critical ? palette.danger : palette.line, lineWidth: DCFRadius.borderWidth)
                    )
            )

            if isCustomising {
                DCFIconButton(systemName: "pencil", accessibilityLabelText: "Edit \(labelTitle)", palette: palette, action: onEdit)
                    .padding(DCFSpacing.xs)
            }
        }
        .animation(smoothGauges ? DCFMotion.fast(reduceMotion: reduceMotion) : nil, value: normalizedProgress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sensor.name)
        .accessibilityValue("\(splitParts.whole)\(splitParts.fraction) \(unitLabel)")
    }

    // MARK: - K-01 Hero Metric Card

    private var heroMetricContent: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink2)
                Spacer()
                if statusLevel != .normal {
                    DiagnosticBadge(
                        title: statusLevel == .critical ? "Critical" : "Caution",
                        icon: statusLevel == .critical ? "exclamationmark.octagon" : "exclamationmark.triangle",
                        color: signalColor
                    )
                } else if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(unitLabel)")
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink3)
                }
            }

            // Y-11: whole number in ink, decimals & unit in ink-3 at 40-50% of numeral size
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(splitParts.whole)
                    .font(DCFTypography.heroNumeral)
                    .monospacedDigit()
                    .foregroundStyle(statusLevel == .normal ? palette.ink : signalColor)
                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.heroUnit)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink3)
                }
                if !unitLabel.isEmpty {
                    Text(" \(unitLabel)")
                        .font(DCFTypography.heroUnit)
                        .foregroundStyle(palette.ink3)
                }
            }

            // V-02 / V-03: single-series 1.5px sparkline with optional dashed hairline
            SparklineShape(values: history.map { sensor.displayValue($0, unitSystem: unitSystem) }, range: range)
                .stroke(statusLevel == .normal ? palette.ink : signalColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(height: 36)
        }
    }

    // MARK: - K-02 Stat Tile variants

    private var radialArcTile: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.labelMedium)
                    .foregroundStyle(palette.ink2)
                Spacer()
                if statusLevel != .normal {
                    Image(systemName: statusLevel == .critical ? "exclamationmark.octagon" : "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundStyle(signalColor)
                }
            }

            HStack(spacing: DCFSpacing.sm) {
                ZStack {
                    HalfArcShape(startAngle: .degrees(145), endAngle: .degrees(395))
                        .stroke(palette.line, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    HalfArcShape(startAngle: .degrees(145), endAngle: .degrees(145 + 250 * normalizedProgress))
                        .stroke(signalColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                }
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(splitParts.whole)
                            .font(DCFTypography.cardNumeral)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink)
                        if !splitParts.fraction.isEmpty {
                            Text(splitParts.fraction)
                                .font(DCFTypography.body)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink3)
                        }
                    }
                    Text(unitLabel)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink3)
                }
            }
        }
    }

    private var barTile: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.labelMedium)
                    .foregroundStyle(palette.ink2)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("Peak \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink3)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(splitParts.whole)
                    .font(DCFTypography.cardNumeral)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink3)
                }
                Text(" \(unitLabel)")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink3)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surface2)
                    Capsule()
                        .fill(signalColor)
                        .frame(width: max(4, geo.size.width * normalizedProgress))
                }
            }
            .frame(height: 6)
        }
    }

    private var statTile: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.labelMedium)
                    .foregroundStyle(palette.ink2)
                Spacer()
                if statusLevel != .normal {
                    Image(systemName: statusLevel == .critical ? "exclamationmark.octagon" : "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundStyle(signalColor)
                }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(splitParts.whole)
                    .font(DCFTypography.cardNumeral)
                    .monospacedDigit()
                    .foregroundStyle(statusLevel == .normal ? palette.ink : signalColor)
                if !splitParts.fraction.isEmpty {
                    Text(splitParts.fraction)
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink3)
                }
                if !unitLabel.isEmpty {
                    Text(" \(unitLabel)")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink3)
                }
            }
            if widget.showPeak, let peak = displayPeak {
                Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(unitLabel)")
                    .font(DCFTypography.label)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink3)
            }
        }
    }

    private var sparklineTile: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack {
                Text(labelTitle)
                    .font(DCFTypography.labelMedium)
                    .foregroundStyle(palette.ink2)
                Spacer()
                Text("\(splitParts.whole)\(splitParts.fraction) \(unitLabel)")
                    .font(DCFTypography.body)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
            }

            SparklineShape(values: history.map { sensor.displayValue($0, unitSystem: unitSystem) }, range: range)
                .stroke(signalColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(height: 52)
        }
    }
}

private struct HalfArcShape: Shape {
    var startAngle: Angle
    var endAngle: Angle

    var animatableData: Double {
        get { endAngle.degrees }
        set { endAngle = .degrees(newValue) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2 - 4
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        return path
    }
}

private struct SparklineShape: Shape {
    let values: [Double]
    let range: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count >= 2 else { return path }
        let span = max(0.0001, range.upperBound - range.lowerBound)
        for (i, v) in values.enumerated() {
            let x = rect.width * CGFloat(i) / CGFloat(values.count - 1)
            let norm = min(1, max(0, (v - range.lowerBound) / span))
            let y = rect.height * (1 - CGFloat(norm))
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}
