import SwiftUI

struct LiveGraphsView: View {
    enum TimeWindow: String, CaseIterable, Identifiable {
        case s15 = "15 s"
        case s30 = "30 s"
        case m1 = "1 min"
        case m2 = "2 min"
        case m5 = "5 min"
        var id: String { rawValue }

        var maxSamples: Int {
            switch self {
            case .s15: return 20
            case .s30: return 40
            case .m1: return 60
            case .m2: return 90
            case .m5: return 150
            }
        }
    }

    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    let palette: DCFPalette

    @State private var timeWindow: TimeWindow = .m1
    @State private var showAddSeries = false

    private var activeSeriesIds: [String] {
        session.config.activeLiveGraphSeriesIds
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Time window")
                            .font(DCFTypography.urbanist(13, weight: .regular))
                            .foregroundStyle(palette.ink2)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(TimeWindow.allCases) { w in
                                    let active = (timeWindow == w)
                                    Button {
                                        AldrinHaptics.tap()
                                        timeWindow = w
                                    } label: {
                                        Text(w.rawValue)
                                            .font(DCFTypography.urbanist(13, weight: active ? .medium : .regular))
                                            .foregroundStyle(active ? palette.onAction : palette.ink)
                                            .padding(.horizontal, 14)
                                            .frame(height: 36)
                                            .background(Capsule().fill(active ? palette.action : palette.surface2))
                                            .overlay(Capsule().stroke(palette.glassEdge, lineWidth: active ? 0 : 0.9))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Rectangle().fill(palette.line).frame(height: 1)

                        Text("Series")
                            .font(DCFTypography.urbanist(13, weight: .regular))
                            .foregroundStyle(palette.ink2)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(activeSeriesIds, id: \.self) { sid in
                                    if let sensor = session.sensor(for: sid) {
                                        HStack(spacing: 6) {
                                            Text(sensor.shortLabel)
                                            Button {
                                                AldrinHaptics.tap()
                                                removeSeries(sid)
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10, weight: .medium))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .font(DCFTypography.urbanist(12.5, weight: .regular))
                                        .foregroundStyle(palette.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 34)
                                        .background(Capsule().fill(palette.surface2))
                                        .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
                                    }
                                }

                                Button {
                                    AldrinHaptics.tap()
                                    showAddSeries = true
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "plus")
                                        Text("Add")
                                    }
                                    .font(DCFTypography.urbanist(12.5, weight: .medium))
                                    .foregroundStyle(palette.ink)
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .background(Capsule().fill(palette.surface2))
                                    .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                ForEach(activeSeriesIds, id: \.self) { sid in
                    if let sensor = session.sensor(for: sid) {
                        seriesChartCard(sensor: sensor)
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showAddSeries) {
            PulseSensorPickerSheet(
                title: "Choose sensor",
                multiSelect: true,
                initialSelection: activeSeriesIds,
                palette: palette
            ) { chosen in
                session.config.liveGraphSeriesIds = chosen.isEmpty ? ["01:0C"] : chosen
            }
            .environmentObject(session)
        }
    }

    private func seriesChartCard(sensor: OBDSensor) -> some View {
        let rawHist = publisher.snapshot.history[sensor.id] ?? []
        let slice = Array(rawHist.suffix(timeWindow.maxSamples))
        let conv = slice.map { sensor.displayValue($0, unitSystem: session.config.unitSystem) }
        let latestRaw = publisher.snapshot.values[sensor.id]
        let unit = sensor.displayUnit(session.config.unitSystem)
        let latestFormatted = sensor.formatValue(latestRaw, unitSystem: session.config.unitSystem)
        let minVal = conv.min()
        let maxVal = conv.max()
        let avgVal = conv.isEmpty ? nil : (conv.reduce(0, +) / Double(conv.count))

        return PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sensor.name)
                            .font(DCFTypography.urbanist(16, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text(conv.count < 2 ? "No data yet" : "\(conv.count) samples")
                            .font(DCFTypography.urbanist(12, weight: .regular))
                            .foregroundStyle(palette.ink3)
                    }
                    Spacer()
                    Text(latestRaw == nil ? "—" : "\(latestFormatted) \(unit)")
                        .font(DCFTypography.rowNumeral)
                        .monospacedDigit()
                        .foregroundStyle(latestRaw == nil ? palette.ink3 : palette.ink)
                }

                ZStack {
                    VStack(spacing: 24) {
                        ForEach(0..<4, id: \.self) { _ in
                            Rectangle().fill(palette.line).frame(height: 1)
                        }
                    }

                    if conv.count < 2 {
                        Text("Waiting for data")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink3)
                    } else {
                        let range = sensor.displayRange(session.config.unitSystem)
                        GeometryReader { geo in
                            let span = max(0.0001, range.upperBound - range.lowerBound)
                            Path { p in
                                for (i, v) in conv.enumerated() {
                                    let x = geo.size.width * CGFloat(i) / CGFloat(conv.count - 1)
                                    let norm = min(1, max(0, (v - range.lowerBound) / span))
                                    let y = geo.size.height * (1 - CGFloat(norm))
                                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                                }
                            }
                            .stroke(palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                .frame(height: 120)

                HStack {
                    Text("−\(timeWindow.rawValue)")
                    Spacer()
                    Text("now")
                }
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink3)

                HStack(spacing: 8) {
                    metricPill("MIN", value: minVal.map { String(format: "%.\(sensor.decimals)f", $0) } ?? "—")
                    metricPill("AVG", value: avgVal.map { String(format: "%.\(sensor.decimals)f", $0) } ?? "—")
                    metricPill("MAX", value: maxVal.map { String(format: "%.\(sensor.decimals)f", $0) } ?? "—")
                }
            }
        }
    }

    private func metricPill(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(DCFTypography.urbanist(10.5, weight: .medium))
                .tracking(1.0)
                .foregroundStyle(palette.ink3)
            Text(value)
                .font(DCFTypography.urbanist(15, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(value == "—" ? palette.ink3 : palette.ink)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface2))
    }

    private func removeSeries(_ id: String) {
        var next = activeSeriesIds
        next.removeAll { $0 == id }
        session.config.liveGraphSeriesIds = next
    }
}
