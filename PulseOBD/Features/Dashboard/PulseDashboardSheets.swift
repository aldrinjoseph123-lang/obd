import SwiftUI

// MARK: - Tile Detail Sheet (`dashboard-tile-detail-oiltemp.png`)

struct PulseTileDetailSheet: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @Environment(\.dismiss) private var dismiss

    let widget: DashboardWidget
    let palette: DCFPalette
    let onEdit: () -> Void
    let onOpenInGraph: (String) -> Void

    private var sensor: OBDSensor? { session.sensor(for: widget.sensorId) }
    private var rawValue: Double? { publisher.snapshot.values[widget.sensorId] }
    private var history: [Double] { publisher.snapshot.history[widget.sensorId] ?? [] }
    private var peakRaw: Double? { publisher.snapshot.peaks[widget.sensorId] }

    private var units: DetailedUnitPrefs { session.config.activeUnits }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { session.config.alerts.contains(where: { $0.sensorId == widget.sensorId && $0.enabled }) },
            set: { enabled in
                if let idx = session.config.alerts.firstIndex(where: { $0.sensorId == widget.sensorId }) {
                    session.config.alerts[idx].enabled = enabled
                } else if enabled, let s = sensor {
                    session.config.alerts.append(
                        AlertRule(
                            sensorId: s.id,
                            enabled: true,
                            limitHigh: s.criticalHigh ?? s.cautionHigh,
                            limitLow: s.criticalLow ?? s.cautionLow,
                            vibrate: true,
                            sound: true
                        )
                    )
                }
            }
        )
    }

    var body: some View {
        let s = sensor
        let convertedHistory = history.compactMap { v in s?.displayValue(v, units: units) }
        let minHist = convertedHistory.min()
        let maxHist = convertedHistory.max() ?? rawValue.flatMap { s?.displayValue($0, units: units) }
        let peakDisp = peakRaw.flatMap { s?.displayValue($0, units: units) }
        let unit = s?.displayUnit(units) ?? ""
        let dec = s?.displayDecimals(units) ?? 1

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Capsule()
                    .fill(palette.line)
                    .frame(width: 36, height: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s?.name ?? widget.sensorId)
                            .font(DCFTypography.urbanist(22, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text(s?.isElantraNPack == true ? "Elantra N" : (s?.category.rawValue ?? "OBD"))
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                    }
                    Spacer()
                    let statusBadge = rawValue == nil ? "No data" : "Live"
                    Text(statusBadge)
                        .font(DCFTypography.urbanist(12, weight: .medium))
                        .foregroundStyle(rawValue == nil ? palette.ink2 : palette.success)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .overlay(Capsule().stroke(palette.line, lineWidth: 1))
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(s?.formatValue(rawValue, units: units) ?? "—")
                        .font(DCFTypography.urbanist(34, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(rawValue == nil ? palette.ink3 : palette.ink)
                    if rawValue != nil && !unit.isEmpty {
                        Text(unit)
                            .font(DCFTypography.urbanist(14, weight: .regular))
                            .foregroundStyle(palette.ink2)
                    }
                }

                PulseGlassCard(palette: palette, cornerRadius: 16, padding: 14) {
                    VStack(spacing: 8) {
                        DetailChartCanvas(
                            values: convertedHistory,
                            range: s?.displayRange(units) ?? 0...100,
                            accent: palette.accent,
                            gridColor: palette.line,
                            emptyInk: palette.ink3
                        )
                        .frame(height: 120)

                        HStack {
                            Text("-60 s")
                            Spacer()
                            Text("now")
                        }
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink3)
                    }
                }

                HStack(spacing: 10) {
                    statMiniCard("MIN", value: minHist.map { formatNum($0, dec: dec) } ?? "—")
                    statMiniCard("MAX", value: maxHist.map { formatNum($0, dec: dec) } ?? "—")
                    statMiniCard("PEAK", value: peakDisp.map { formatNum($0, dec: dec) } ?? "—")
                }

                if let s {
                    let dispRange = s.displayRange(units)
                    VStack(spacing: 0) {
                        infoRow("Source", value: "\(s.header) · \(s.command.isEmpty ? "Derived" : s.command)")
                        rowDivider
                        infoRow("Gauge range", value: "\(formatNum(dispRange.lowerBound, dec: dec)) – \(formatNum(dispRange.upperBound, dec: dec)) \(unit)")
                        if let ch = s.cautionHigh {
                            rowDivider
                            infoRow("Caution", value: "above \(formatNum(s.displayValue(ch, units: units), dec: dec)) \(unit)", valueColor: palette.warning)
                        }
                        if let cr = s.criticalHigh {
                            rowDivider
                            infoRow("Critical", value: "above \(formatNum(s.displayValue(cr, units: units), dec: dec)) \(unit)", valueColor: palette.danger)
                        }
                    }

                    if !s.notes.isEmpty {
                        Text(s.notes)
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                            .padding(.top, 4)
                    }
                }

                Toggle(isOn: alertBinding) {
                    Text("Alert me when out of range")
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink)
                }
                .tint(palette.action)
                .padding(.vertical, 4)

                infoRow(
                    "Car reports it",
                    value: session.supportedStandardPIDs.contains(widget.sensorId) || session.lifecycleState.isLiveOrSimulated
                        ? "Supported"
                        : "Unknown until connected"
                )

                HStack(spacing: 10) {
                    Button {
                        AldrinHaptics.tap()
                        dismiss()
                        onEdit()
                    } label: {
                        Text("Edit")
                            .font(DCFTypography.buttonLabel)
                            .foregroundStyle(palette.onAction)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Capsule().fill(palette.action))
                    }
                    .buttonStyle(.plain)

                    Button {
                        AldrinHaptics.tap()
                        session.resetPeaks()
                    } label: {
                        Text("Reset peaks")
                            .font(DCFTypography.urbanist(14, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Capsule().fill(palette.surface2))
                            .overlay(Capsule().stroke(palette.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        AldrinHaptics.tap()
                        dismiss()
                        onOpenInGraph(widget.sensorId)
                    } label: {
                        Text("Graph")
                            .font(DCFTypography.urbanist(14, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Capsule().fill(palette.surface2))
                            .overlay(Capsule().stroke(palette.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 22)
        }
        .background(palette.surface.ignoresSafeArea())
    }

    private func statMiniCard(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(DCFTypography.urbanist(11, weight: .medium))
                .tracking(1.1)
                .foregroundStyle(palette.ink3)
            Text(value)
                .font(DCFTypography.rowNumeral)
                .monospacedDigit()
                .foregroundStyle(value == "—" ? palette.ink3 : palette.ink)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface2))
    }

    private func infoRow(_ label: String, value: String, valueColor: Color? = nil) -> some View {
        HStack {
            Text(label)
                .font(DCFTypography.appBody)
                .foregroundStyle(palette.ink)
            Spacer()
            Text(value)
                .font(DCFTypography.appBody)
                .monospacedDigit()
                .foregroundStyle(valueColor ?? palette.ink2)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
    }

    private var rowDivider: some View {
        Rectangle().fill(palette.line).frame(height: 1)
    }

    private func formatNum(_ v: Double, dec: Int) -> String {
        String(format: "%.\(dec)f", v)
    }
}

private struct DetailChartCanvas: View {
    let values: [Double]
    let range: ClosedRange<Double>
    let accent: Color
    let gridColor: Color
    let emptyInk: Color

    var body: some View {
        ZStack {
            VStack(spacing: 24) {
                ForEach(0..<4, id: \.self) { _ in
                    Rectangle().fill(gridColor).frame(height: 1)
                }
            }
            if values.count < 2 {
                Text("Waiting for data")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(emptyInk)
            } else {
                GeometryReader { geo in
                    let span = max(0.0001, range.upperBound - range.lowerBound)
                    Path { p in
                        for (i, v) in values.enumerated() {
                            let x = geo.size.width * CGFloat(i) / CGFloat(values.count - 1)
                            let norm = min(1, max(0, (v - range.lowerBound) / span))
                            let y = geo.size.height * (1 - CGFloat(norm))
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

// MARK: - Edit Gauge Sheet (`customise-edit-gauge.png`)

struct PulseEditGaugeSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss

    @State private var draft: DashboardWidget
    @State private var customMinText: String
    @State private var customMaxText: String
    @State private var limitLowText: String
    @State private var limitHighText: String
    @State private var decimalsIndex: Double
    @State private var showSensorPicker = false
    @State private var didConvertInitialValues = false

    let pageColumns: Int
    let palette: DCFPalette
    let onSave: (DashboardWidget) -> Void
    let onDelete: () -> Void

    private let colorSwatches: [String?] = [
        nil, "#ffffff", "#b8bcc4", "#eab354", "#5ee6a8", "#3db4ff", "#ff7a3d", "#b38cf5"
    ]

    init(
        widget: DashboardWidget,
        pageColumns: Int,
        palette: DCFPalette,
        onSave: @escaping (DashboardWidget) -> Void,
        onDelete: @escaping () -> Void
    ) {
        _draft = State(initialValue: widget)
        _customMinText = State(initialValue: widget.customMin.map { String(format: "%.1f", $0) } ?? "")
        _customMaxText = State(initialValue: widget.customMax.map { String(format: "%.1f", $0) } ?? "")
        _limitLowText = State(initialValue: widget.limitLow.map { String(format: "%.1f", $0) } ?? "")
        _limitHighText = State(initialValue: widget.limitHigh.map { String(format: "%.1f", $0) } ?? "")
        _decimalsIndex = State(initialValue: Double((widget.customDecimals ?? -1) + 1))
        self.pageColumns = max(1, pageColumns)
        self.palette = palette
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var activeSensor: OBDSensor? {
        session.sensor(for: draft.sensorId)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Edit gauge")
                    .font(DCFTypography.urbanist(22, weight: .regular))
                    .foregroundStyle(palette.ink)
                    .padding(.top, 8)

                // Sensor picker row
                Button {
                    AldrinHaptics.tap()
                    showSensorPicker = true
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("SENSOR")
                                .font(DCFTypography.urbanist(11, weight: .medium))
                                .tracking(1.1)
                                .foregroundStyle(palette.ink3)
                            Text(activeSensor?.name ?? draft.sensorId)
                                .font(DCFTypography.body)
                                .foregroundStyle(palette.ink)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Text("Change")
                            Image(systemName: "chevron.right")
                        }
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)

                // Style chips
                VStack(alignment: .leading, spacing: 8) {
                    Text("Style")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(WidgetStyle.allCases) { st in
                                let active = draft.style == st
                                Button {
                                    AldrinHaptics.tap()
                                    draft.style = st
                                } label: {
                                    Text(st.rawValue)
                                        .font(DCFTypography.urbanist(13, weight: .medium))
                                        .foregroundStyle(active ? palette.onAction : palette.ink)
                                        .padding(.horizontal, 16)
                                        .frame(height: 36)
                                        .background(Capsule().fill(active ? palette.action : palette.surface2))
                                        .overlay(Capsule().stroke(palette.line, lineWidth: active ? 0 : 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Width slider
                if pageColumns > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Width: \(draft.span) of \(pageColumns) columns (portrait)")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink)
                        Slider(
                            value: Binding(
                                get: { Double(min(draft.span, pageColumns)) },
                                set: { draft.span = Int($0.rounded()) }
                            ),
                            in: 1...Double(pageColumns),
                            step: 1
                        )
                        .tint(palette.action)
                    }
                }

                // Height slider
                VStack(alignment: .leading, spacing: 4) {
                    Text("Height: \(draft.spanRows)×")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                    Slider(
                        value: Binding(
                            get: { Double(draft.spanRows) },
                            set: { draft.spanRows = Int($0.rounded()) }
                        ),
                        in: 1...2,
                        step: 1
                    )
                    .tint(palette.action)
                }

                // Label input
                TextField(
                    "Label (optional)",
                    text: Binding(
                        get: { draft.customLabel ?? "" },
                        set: { draft.customLabel = $0.isEmpty ? nil : $0 }
                    )
                )
                .font(DCFTypography.body)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))

                // Scale Min/Max
                VStack(alignment: .leading, spacing: 6) {
                    let s = activeSensor
                    let units = session.config.activeUnits
                    let r = s?.displayRange(units) ?? 0...100
                    let unit = s?.displayUnit(units) ?? ""
                    let dec = s?.displayDecimals(units) ?? 1
                    Text("Scale (blank = default \(String(format: "%.\(dec)f", r.lowerBound))...\(String(format: "%.\(dec)f", r.upperBound)) \(unit))")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                    HStack(spacing: 10) {
                        labeledInput("Min", text: $customMinText, unit: unit)
                        labeledInput("Max", text: $customMaxText, unit: unit)
                    }
                }

                // Limits Below/Above
                VStack(alignment: .leading, spacing: 6) {
                    let u = activeSensor?.displayUnit(session.config.activeUnits) ?? ""
                    Text("Limits — the pod turns red past these")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                    HStack(spacing: 10) {
                        labeledInput("Below", text: $limitLowText, unit: u)
                        labeledInput("Above", text: $limitHighText, unit: u)
                    }
                }

                // Decimals slider
                VStack(alignment: .leading, spacing: 4) {
                    let idx = Int(decimalsIndex.rounded())
                    Text("Decimals: \(idx == 0 ? "auto" : "\(idx - 1)")")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                    Slider(value: $decimalsIndex, in: 0...4, step: 1)
                        .tint(palette.action)
                }

                Toggle(isOn: $draft.showPeak) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show peak value")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink)
                        Text("Highest value since peaks were reset")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }
                }
                .tint(palette.action)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Colour")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                    HStack(spacing: 10) {
                        ForEach(Array(colorSwatches.enumerated()), id: \.offset) { _, hex in
                            let selected = draft.accentColorHex == hex
                            Button {
                                AldrinHaptics.tap()
                                draft.accentColorHex = hex
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(hex.map { Color(dcfString: $0) } ?? palette.surface2)
                                        .frame(width: 30, height: 30)
                                    if hex == nil {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.ink)
                                    }
                                    if selected {
                                        Circle().stroke(palette.ink, lineWidth: 2).frame(width: 36, height: 36)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Button(role: .destructive) {
                        AldrinHaptics.tap()
                        onDelete()
                        dismiss()
                    } label: {
                        Text("Remove")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.danger)
                    }
                    Spacer()
                    Button("Cancel") {
                        dismiss()
                    }
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                    .padding(.trailing, 12)

                    Button {
                        AldrinHaptics.tap()
                        var next = draft
                        let units = session.config.activeUnits
                        if let s = activeSensor {
                            next.customMin = Double(customMinText).map { s.metricValue(fromDisplayValue: $0, units: units) }
                            next.customMax = Double(customMaxText).map { s.metricValue(fromDisplayValue: $0, units: units) }
                            next.limitLow = Double(limitLowText).map { s.metricValue(fromDisplayValue: $0, units: units) }
                            next.limitHigh = Double(limitHighText).map { s.metricValue(fromDisplayValue: $0, units: units) }
                        } else {
                            next.customMin = Double(customMinText)
                            next.customMax = Double(customMaxText)
                            next.limitLow = Double(limitLowText)
                            next.limitHigh = Double(limitHighText)
                        }
                        let idx = Int(decimalsIndex.rounded())
                        next.customDecimals = idx == 0 ? nil : (idx - 1)
                        onSave(next)
                        dismiss()
                    } label: {
                        Text("Save")
                            .font(DCFTypography.buttonLabel)
                            .foregroundStyle(palette.onAction)
                            .padding(.horizontal, 20)
                            .frame(height: 40)
                            .background(Capsule().fill(palette.action))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)
            }
            .padding(20)
        }
        .background(palette.surface.ignoresSafeArea())
        .onAppear {
            guard !didConvertInitialValues else { return }
            didConvertInitialValues = true
            let units = session.config.activeUnits
            if let s = activeSensor {
                let dec = s.displayDecimals(units)
                if let cmin = draft.customMin {
                    customMinText = String(format: "%.\(dec)f", s.displayValue(cmin, units: units))
                }
                if let cmax = draft.customMax {
                    customMaxText = String(format: "%.\(dec)f", s.displayValue(cmax, units: units))
                }
                if let llow = draft.limitLow {
                    limitLowText = String(format: "%.\(dec)f", s.displayValue(llow, units: units))
                }
                if let lhigh = draft.limitHigh {
                    limitHighText = String(format: "%.\(dec)f", s.displayValue(lhigh, units: units))
                }
            }
        }
        .sheet(isPresented: $showSensorPicker) {
            PulseSensorPickerSheet(
                title: "Choose sensor",
                multiSelect: false,
                initialSelection: [draft.sensorId],
                palette: palette
            ) { chosen in
                if let first = chosen.first, first != draft.sensorId {
                    draft.sensorId = first
                    customMinText = ""
                    customMaxText = ""
                    limitLowText = ""
                    limitHighText = ""
                }
            }
            .environmentObject(session)
        }
    }

    private func labeledInput(_ title: String, text: Binding<String>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink2)
            HStack {
                TextField("—", text: text)
                    .keyboardType(.numbersAndPunctuation)
                    .font(DCFTypography.body)
                if !unit.isEmpty {
                    Text(unit)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface2))
        }
    }
}

// MARK: - Page Settings Sheet (`customise-page-settings.png`)

struct PulsePageSettingsSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss

    let pageIndex: Int
    let palette: DCFPalette

    @State private var name: String
    @State private var columns: Int

    init(page: DashboardPage, pageIndex: Int, palette: DCFPalette) {
        self.pageIndex = pageIndex
        self.palette = palette
        _name = State(initialValue: page.title)
        _columns = State(initialValue: page.columns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Page settings")
                .font(DCFTypography.urbanist(22, weight: .regular))
                .foregroundStyle(palette.ink)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 6) {
                Text("Page name")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
                TextField("Page name", text: $name)
                    .font(DCFTypography.body)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Columns")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                HStack(spacing: 12) {
                    ForEach(1...4, id: \.self) { count in
                        let active = columns == count
                        Button {
                            AldrinHaptics.tap()
                            columns = count
                        } label: {
                            Text("\(count)")
                                .font(DCFTypography.buttonLabel)
                                .foregroundStyle(active ? palette.onAction : palette.ink)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(active ? palette.action : palette.surface2))
                                .overlay(Circle().stroke(palette.line, lineWidth: active ? 0 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                pillAction("◀ Move", disabled: pageIndex <= 0) {
                    session.config.pages.swapAt(pageIndex, pageIndex - 1)
                    session.activePageIndex = pageIndex - 1
                    dismiss()
                }
                pillAction("Move ▶", disabled: pageIndex >= session.config.pages.count - 1) {
                    session.config.pages.swapAt(pageIndex, pageIndex + 1)
                    session.activePageIndex = pageIndex + 1
                    dismiss()
                }
            }

            HStack(spacing: 10) {
                pillAction("Duplicate", icon: "doc.on.doc") {
                    guard session.config.pages.indices.contains(pageIndex) else { return }
                    var dup = session.config.pages[pageIndex]
                    dup.id = "page_\(UUID().uuidString.prefix(6))"
                    dup.title = "\(dup.title) copy"
                    dup.widgets = dup.widgets.map { w in
                        var copy = w
                        copy.id = UUID().uuidString
                        return copy
                    }
                    session.config.pages.insert(dup, at: pageIndex + 1)
                    session.activePageIndex = pageIndex + 1
                    dismiss()
                }
                pillAction("Delete", icon: "trash", disabled: session.config.pages.count <= 1) {
                    session.config.pages.remove(at: pageIndex)
                    session.activePageIndex = max(0, min(pageIndex, session.config.pages.count - 1))
                    dismiss()
                }
            }

            pillAction("Restore default pages", icon: "arrow.clockwise") {
                session.restoreDefaultPages()
                dismiss()
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                    .padding(.trailing, 14)

                Button {
                    if session.config.pages.indices.contains(pageIndex) {
                        session.config.pages[pageIndex].title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Page \(pageIndex + 1)" : name
                        session.config.pages[pageIndex].columns = columns
                    }
                    dismiss()
                } label: {
                    Text("Save")
                        .font(DCFTypography.buttonLabel)
                        .foregroundStyle(palette.onAction)
                        .padding(.horizontal, 20)
                        .frame(height: 40)
                        .background(Capsule().fill(palette.action))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(palette.surface.ignoresSafeArea())
    }

    private func pillAction(_ title: String, icon: String? = nil, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            AldrinHaptics.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .font(DCFTypography.urbanist(14, weight: .medium))
            .foregroundStyle(disabled ? palette.ink3 : palette.ink)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(Capsule().fill(palette.surface2))
            .overlay(Capsule().stroke(palette.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// MARK: - Searchable Multi/Single Sensor Picker (`customise-add-gauge.png`, `livegraphs-add-series.png`)

struct PulseSensorPickerSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss

    let title: String
    let multiSelect: Bool
    let palette: DCFPalette
    let onDone: ([String]) -> Void

    @State private var query = ""
    @State private var selectedIds: Set<String>

    init(
        title: String,
        multiSelect: Bool,
        initialSelection: [String] = [],
        palette: DCFPalette,
        onDone: @escaping ([String]) -> Void
    ) {
        self.title = title
        self.multiSelect = multiSelect
        self.palette = palette
        self.onDone = onDone
        _selectedIds = State(initialValue: Set(initialSelection))
    }

    private var groupedSensors: [(String, [OBDSensor])] {
        let all = session.allSensors.filter { s in
            guard !query.isEmpty else { return true }
            return s.name.localizedCaseInsensitiveContains(query)
                || s.shortLabel.localizedCaseInsensitiveContains(query)
                || s.command.localizedCaseInsensitiveContains(query)
        }
        var result: [(String, [OBDSensor])] = []
        for cat in SensorCategory.allCases {
            let items = all.filter { $0.category == cat }
            if !items.isEmpty {
                result.append((cat.rawValue.uppercased(), items))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(DCFTypography.urbanist(22, weight: .regular))
                .foregroundStyle(palette.ink)
                .padding(.top, 12)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.ink3)
                TextField("Search sensors", text: $query)
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface2))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(groupedSensors, id: \.0) { header, items in
                        Text(header)
                            .font(DCFTypography.urbanist(11, weight: .medium))
                            .tracking(1.3)
                            .foregroundStyle(palette.ink3)
                            .padding(.top, 4)

                        ForEach(items) { s in
                            let checked = selectedIds.contains(s.id)
                            Button {
                                AldrinHaptics.tap()
                                if multiSelect {
                                    if checked { selectedIds.remove(s.id) } else { selectedIds.insert(s.id) }
                                } else {
                                    onDone([s.id])
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 19))
                                        .foregroundStyle(checked ? palette.action : palette.ink3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.name)
                                            .font(DCFTypography.body)
                                            .foregroundStyle(palette.ink)
                                        Text(s.command.isEmpty ? "Calculated sensor" : (s.isElantraNPack ? "Hyundai \(s.header) · \(s.command)" : "OBD PID \(s.command)"))
                                            .font(DCFTypography.label)
                                            .foregroundStyle(palette.ink2)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if multiSelect {
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                        .padding(.trailing, 14)

                    Button {
                        onDone(Array(selectedIds))
                        dismiss()
                    } label: {
                        Text("Done (\(selectedIds.count))")
                            .font(DCFTypography.buttonLabel)
                            .foregroundStyle(palette.onAction)
                            .padding(.horizontal, 20)
                            .frame(height: 42)
                            .background(Capsule().fill(palette.action))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .background(palette.surface.ignoresSafeArea())
    }
}

// MARK: - Fullscreen Drive View (`drive-view-1.png`)

struct PulseDriveView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    private let fallbackPalette: DCFPalette

    init(publisher: TelemetryPublisher, palette: DCFPalette) {
        self.publisher = publisher
        self.fallbackPalette = palette
    }

    private var palette: DCFPalette {
        DCFPalette.palette(
            for: session.config.theme.appearanceMode,
            signalChoice: session.config.theme.activeSignal,
            driveMode: session.config.theme.activeDriveMode,
            glassBlur: session.config.theme.isGlassBlurEnabled,
            systemColorScheme: systemColorScheme
        )
    }

    var body: some View {
        GeometryReader { outerGeo in
            let isLandscape = outerGeo.size.width > outerGeo.size.height
            ZStack {
                PulseModeBackdrop(
                    mode: session.config.theme.activeDriveMode,
                    isDark: palette.isDark,
                    elantraNBranding: session.config.theme.isElantraNBrandingEnabled
                )

                VStack(spacing: isLandscape ? 8 : 12) {
                    // Top indicator dots + Car off badge
                    HStack {
                        Spacer()
                        HStack(spacing: 5) {
                            ForEach(session.config.pages.indices, id: \.self) { i in
                                Button {
                                    AldrinHaptics.tap()
                                    withAnimation { session.activePageIndex = i }
                                } label: {
                                    Capsule()
                                        .fill(i == session.activePageIndex ? palette.ink : palette.ink3.opacity(0.4))
                                        .frame(width: i == session.activePageIndex ? 16 : 5, height: 5)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(session.lifecycleState.isLiveOrSimulated ? palette.success : palette.ink3)
                                .frame(width: 7, height: 7)
                            Text(session.lifecycleState.isLiveOrSimulated ? "Live" : "Car off")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(palette.glassFill))
                        .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.8))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, isLandscape ? 4 : 8)

                    // Swipeable Dashboard Pages in uncluttered Drive layout
                    TabView(selection: $session.activePageIndex) {
                        ForEach(Array(session.config.pages.enumerated()), id: \.element.id) { idx, page in
                            drivePageContent(page, isLandscape: isLandscape)
                                .tag(idx)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))

                    // Bottom quick mode bar (`ECO | NRM | SPT | N | exit`)
                    HStack(spacing: 8) {
                        ForEach(PulseDriveMode.allCases) { mode in
                            let active = session.config.theme.activeDriveMode == mode
                            let btnShape = PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 12)
                            Button {
                                AldrinHaptics.tap()
                                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.25)) {
                                    session.config.theme.driveMode = mode
                                    session.config.theme.signal = mode.defaultSignal
                                }
                            } label: {
                                Text(mode.shortCode)
                                    .font(DCFTypography.urbanist(12, weight: .semibold))
                                    .italic(mode == .n)
                                    .tracking(0.9)
                                    .foregroundStyle(active ? palette.ink : palette.ink2)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: isLandscape ? 38 : 46)
                                    .background(btnShape.fill(palette.glassFill))
                                    .overlay(btnShape.stroke(active ? palette.ink : palette.glassEdge, lineWidth: active ? 1.5 : 0.8))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            AldrinHaptics.tap()
                            dismiss()
                        } label: {
                            let exitShape = PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 12)
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .frame(width: 52, height: isLandscape ? 38 : 46)
                                .background(exitShape.fill(palette.glassFill))
                                .overlay(exitShape.stroke(palette.glassEdge, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Exit drive view")
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, isLandscape ? 6 : 10)
                }
            }
        }
    }

    @ViewBuilder
    private func drivePageContent(_ page: DashboardPage, isLandscape: Bool) -> some View {
        let units = session.config.activeUnits
        if isLandscape {
            HStack(alignment: .top, spacing: 12) {
                if let hero = page.widgets.first, let heroSensor = session.sensor(for: hero.sensorId) {
                    GaugeCard(
                        widget: hero,
                        sensor: heroSensor,
                        rawValue: publisher.snapshot.values[hero.sensorId],
                        peakValue: publisher.snapshot.peaks[hero.sensorId],
                        history: publisher.snapshot.history[hero.sensorId] ?? [],
                        unitSystem: session.config.unitSystem,
                        units: units,
                        palette: palette,
                        smoothGauges: session.config.theme.smoothGauges,
                        isCustomising: false,
                        isCompact: true,
                        highlightSignal: true,
                        onEdit: {}
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                let rest = Array(page.widgets.dropFirst().prefix(4))
                let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                ScrollView {
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(rest) { widget in
                            if let sensor = session.sensor(for: widget.sensorId) {
                                GaugeCard(
                                    widget: widget,
                                    sensor: sensor,
                                    rawValue: publisher.snapshot.values[widget.sensorId],
                                    peakValue: publisher.snapshot.peaks[widget.sensorId],
                                    history: publisher.snapshot.history[widget.sensorId] ?? [],
                                    unitSystem: session.config.unitSystem,
                                    units: units,
                                    palette: palette,
                                    smoothGauges: session.config.theme.smoothGauges,
                                    isCustomising: false,
                                    isCompact: true,
                                    onEdit: {}
                                )
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    if let hero = page.widgets.first, let heroSensor = session.sensor(for: hero.sensorId) {
                        GaugeCard(
                            widget: hero,
                            sensor: heroSensor,
                            rawValue: publisher.snapshot.values[hero.sensorId],
                            peakValue: publisher.snapshot.peaks[hero.sensorId],
                            history: publisher.snapshot.history[hero.sensorId] ?? [],
                            unitSystem: session.config.unitSystem,
                            units: units,
                            palette: palette,
                            smoothGauges: session.config.theme.smoothGauges,
                            isCustomising: false,
                            highlightSignal: true,
                            onEdit: {}
                        )
                        .frame(minHeight: 204)
                    }

                    let rest = Array(page.widgets.dropFirst().prefix(4))
                    let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(rest) { widget in
                            if let sensor = session.sensor(for: widget.sensorId) {
                                GaugeCard(
                                    widget: widget,
                                    sensor: sensor,
                                    rawValue: publisher.snapshot.values[widget.sensorId],
                                    peakValue: publisher.snapshot.peaks[widget.sensorId],
                                    history: publisher.snapshot.history[widget.sensorId] ?? [],
                                    unitSystem: session.config.unitSystem,
                                    units: units,
                                    palette: palette,
                                    smoothGauges: session.config.theme.smoothGauges,
                                    isCustomising: false,
                                    onEdit: {}
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}
