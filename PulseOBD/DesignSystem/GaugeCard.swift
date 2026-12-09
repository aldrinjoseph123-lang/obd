import SwiftUI

struct GaugeCard: View {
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
    private var range: ClosedRange<Double> { sensor.displayRange(unitSystem) }
    private var displayValue: Double? { rawValue.map { sensor.displayValue($0, unitSystem: unitSystem) } }
    private var displayPeak: Double? { peakValue.map { sensor.displayValue($0, unitSystem: unitSystem) } }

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

    private var formattedValue: String {
        sensor.formatValue(rawValue, unitSystem: unitSystem)
    }

    private var unitLabel: String {
        sensor.displayUnit(unitSystem)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch widget.style {
                case .heroArc: heroArcContent
                case .arc: radialArcContent
                case .bar: barContent
                case .number: numberContent
                case .sparkline: sparklineContent
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: widget.style == .heroArc ? 176 : 126, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(PulseSurface.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(statusColor == .red ? Color.red.opacity(0.7) : PulseSurface.separator.opacity(0.35), lineWidth: 1)
                    )
            )

            if isCustomising {
                Button(action: onEdit) {
                    Image(systemName: "pencil.circle.fill")
                        .font(.title3)
                        .foregroundStyle(theme.primaryAccent, PulseSurface.cardBackground)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Edit \(labelTitle) gauge")
            }
        }
        .animation(themePrefs.smoothGauges ? .easeOut(duration: 0.14) : nil, value: normalizedProgress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sensor.name)
        .accessibilityValue("\(formattedValue) \(unitLabel)")
    }

    private var heroArcContent: some View {
        HStack(spacing: 16) {
            ZStack {
                ArcShape(startAngle: .degrees(135), endAngle: .degrees(405))
                    .stroke(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 12, lineCap: .round))

                ArcShape(startAngle: .degrees(135), endAngle: .degrees(135 + 270 * normalizedProgress))
                    .stroke(
                        AngularGradient(
                            colors: [theme.primaryAccent, statusColor, theme.secondaryAccent],
                            center: .center,
                            startAngle: .degrees(135),
                            endAngle: .degrees(405)
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )

                VStack(spacing: 2) {
                    Text(formattedValue)
                        .font(PulseTypography.numeric(32))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(unitLabel.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(statusColor)
                }
            }
            .frame(width: 142, height: 142)

            VStack(alignment: .leading, spacing: 6) {
                Text(labelTitle.uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(sensor.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer()

                if widget.showPeak, let peak = displayPeak {
                    Label(
                        "Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(unitLabel)",
                        systemImage: "arrow.up.to.line"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var radialArcContent: some View {
        VStack(spacing: 6) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("PK \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryAccent)
                }
            }

            ZStack {
                ArcShape(startAngle: .degrees(145), endAngle: .degrees(395))
                    .stroke(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                ArcShape(startAngle: .degrees(145), endAngle: .degrees(145 + 250 * normalizedProgress))
                    .stroke(statusColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))

                VStack(spacing: 0) {
                    Text(formattedValue)
                        .font(PulseTypography.numeric(22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(unitLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 80)
        }
    }

    private var barContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if widget.showPeak, let peak = displayPeak {
                    Text("PK \(String(format: "%.\(sensor.decimals)f", peak))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryAccent)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formattedValue)
                    .font(PulseTypography.numeric(26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(unitLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(LinearGradient(colors: [theme.primaryAccent, statusColor], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * normalizedProgress))
                }
            }
            .frame(height: 8)
        }
    }

    private var numberContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Circle()
                    .fill(rawValue == nil ? Color.secondary.opacity(0.3) : statusColor)
                    .frame(width: 7, height: 7)
            }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(formattedValue)
                    .font(PulseTypography.numeric(32))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(unitLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(statusColor)
            }
            if widget.showPeak, let peak = displayPeak {
                Text("Peak \(String(format: "%.\(sensor.decimals)f", peak)) \(unitLabel)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var sparklineContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(labelTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(formattedValue) \(unitLabel)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }

            SparklineLine(values: history.map { sensor.displayValue($0, unitSystem: unitSystem) }, range: range)
                .stroke(statusColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(height: 54)
        }
    }
}

private struct ArcShape: Shape {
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

private struct SparklineLine: Shape {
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
