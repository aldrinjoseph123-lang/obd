import SwiftUI

struct GaugeWidgetView: View {
    let widget: DashboardWidget
    let sensor: OBDSensor
    let rawValue: Double?
    let peakValue: Double?
    let history: [Double]
    let unitSystem: UnitSystem
    let themePrefs: ThemePrefs
    let isCustomising: Bool
    var onEdit: () -> Void

    private var theme: DriveTheme { themePrefs.driveTheme }

    private var range: ClosedRange<Double> {
        sensor.displayRange(unitSystem)
    }

    private var displayValue: Double? {
        rawValue.map { sensor.displayValue($0, unitSystem: unitSystem) }
    }

    private var displayPeak: Double? {
        peakValue.map { sensor.displayValue($0, unitSystem: unitSystem) }
    }

    private var normalizedProgress: Double {
        guard let v = displayValue else { return 0 }
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1, max(0, (v - range.lowerBound) / span))
    }

    private var statusColor: Color {
        guard let raw = rawValue else { return theme.primaryAccent }
        if let ch = sensor.criticalHigh, raw >= ch { return .red }
        if let cl = sensor.criticalLow, raw <= cl { return .red }
        if let wh = sensor.cautionHigh, raw >= wh { return .orange }
        if let wl = sensor.cautionLow, raw <= wl { return .orange }
        return theme.primaryAccent
    }

    private var labelTitle: String {
        widget.customLabel?.isEmpty == false ? widget.customLabel! : sensor.shortLabel
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch widget.style {
                case .heroArc:
                    heroArcContent
                case .arc:
                    radialArcContent
                case .bar:
                    barContent
                case .number:
                    numberContent
                case .sparkline:
                    sparklineContent
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: widget.style == .heroArc ? 190 : 128, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.glassFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(statusColor == .red ? Color.red.opacity(0.65) : theme.glassBorder, lineWidth: 1)
                    )
            )

            if isCustomising {
                Button(action: onEdit) {
                    Image(systemName: "pencil.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(theme.primaryAccent, Color.black.opacity(0.75))
                }
                .padding(8)
            }
        }
        .animation(themePrefs.smoothGauges ? .easeOut(duration: 0.14) : nil, value: normalizedProgress)
    }

    // MARK: - Hero Arc

    private var heroArcContent: some View {
        HStack(spacing: 16) {
            ZStack {
                ArcTrackShape(startAngle: .degrees(135), endAngle: .degrees(405))
                    .stroke(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 14, lineCap: .round))

                ArcTrackShape(
                    startAngle: .degrees(135),
                    endAngle: .degrees(135 + 270 * normalizedProgress)
                )
                .stroke(
                    AngularGradient(
                        colors: [theme.primaryAccent, statusColor, theme.secondaryAccent],
                        center: .center,
                        startAngle: .degrees(135),
                        endAngle: .degrees(405)
                    ),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )

                VStack(spacing: 2) {
                    Text(sensor.formatValue(rawValue, unitSystem: unitSystem))
                        .font(.urbanist(36, weight: .heavy, italic: true))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text(sensor.displayUnit(unitSystem).uppercased())
                        .font(.urbanist(11, weight: .bold))
                        .foregroundStyle(statusColor)
                }
            }
            .frame(width: 152, height: 152)

            VStack(alignment: .leading, spacing: 8) {
                Text(labelTitle.uppercased())
                    .font(.urbanist(13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.72))

                Text(sensor.name)
                    .font(.urbanist(16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Spacer()

                if widget.showPeak, let peak = displayPeak {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.to.line")
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryAccent)
                        Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(sensor.displayUnit(unitSystem))")
                            .font(.urbanist(12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.75))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Radial Arc

    private var radialArcContent: some View {
        VStack(spacing: 6) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.urbanist(11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("PK \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(.urbanist(10, weight: .bold))
                        .foregroundStyle(theme.secondaryAccent)
                }
            }

            ZStack {
                ArcTrackShape(startAngle: .degrees(145), endAngle: .degrees(395))
                    .stroke(Color.white.opacity(0.1), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                ArcTrackShape(startAngle: .degrees(145), endAngle: .degrees(145 + 250 * normalizedProgress))
                    .stroke(statusColor, style: StrokeStyle(lineWidth: 9, lineCap: .round))

                VStack(spacing: 0) {
                    Text(sensor.formatValue(rawValue, unitSystem: unitSystem))
                        .font(.urbanist(24, weight: .bold, italic: true))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text(sensor.displayUnit(unitSystem))
                        .font(.urbanist(11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }
            .frame(height: 82)
        }
    }

    // MARK: - Bar Gauge

    private var barContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.urbanist(11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("PK \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(.urbanist(10, weight: .bold))
                        .foregroundStyle(theme.secondaryAccent)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(sensor.formatValue(rawValue, unitSystem: unitSystem))
                    .font(.urbanist(28, weight: .bold, italic: true))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text(sensor.displayUnit(unitSystem))
                    .font(.urbanist(12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [theme.primaryAccent, statusColor], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * normalizedProgress))
                }
            }
            .frame(height: 10)
        }
    }

    // MARK: - Digital KPI

    private var numberContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.urbanist(11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                Circle()
                    .fill(rawValue == nil ? Color.white.opacity(0.25) : statusColor)
                    .frame(width: 7, height: 7)
            }

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(sensor.formatValue(rawValue, unitSystem: unitSystem))
                    .font(.urbanist(34, weight: .heavy, italic: true))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text(sensor.displayUnit(unitSystem))
                    .font(.urbanist(13, weight: .semibold))
                    .foregroundStyle(statusColor)
            }

            if widget.showPeak, let peak = displayPeak {
                Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(sensor.displayUnit(unitSystem))")
                    .font(.urbanist(11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
        }
    }

    // MARK: - Sparkline

    private var sparklineContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.urbanist(11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.65))
                Spacer()
                Text("\(sensor.formatValue(rawValue, unitSystem: unitSystem)) \(sensor.displayUnit(unitSystem))")
                    .font(.urbanist(15, weight: .bold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }

            SparklineShape(values: history.map { sensor.displayValue($0, unitSystem: unitSystem) }, range: range)
                .stroke(statusColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .frame(height: 58)
                .background(
                    SparklineFillShape(values: history.map { sensor.displayValue($0, unitSystem: unitSystem) }, range: range)
                        .fill(LinearGradient(colors: [statusColor.opacity(0.32), .clear], startPoint: .top, endPoint: .bottom))
                )
        }
    }
}

private struct ArcTrackShape: Shape {
    var startAngle: Angle
    var endAngle: Angle

    var animatableData: Double {
        get { endAngle.degrees }
        set { endAngle = .degrees(newValue) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2 - 8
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

private struct SparklineFillShape: Shape {
    let values: [Double]
    let range: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        var path = SparklineShape(values: values, range: range).path(in: rect)
        guard values.count >= 2 else { return path }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}
