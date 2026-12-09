import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette

    @State private var editingWidget: DashboardWidget?
    @State private var showAddWidgetSheet = false
    @State private var showAddPageSheet = false
    @State private var show3DCarSheet = false
    @Namespace private var pageTabNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    headerBandSection

                    headerControlsRow

                    if let banner = session.recoveredAlertBanner {
                        DCFWarningCard(
                            isCritical: false,
                            cause: "Previous session interrupted",
                            impact: banner,
                            actionTitle: nil,
                            palette: palette
                        )
                    }

                    if !session.activeAnomalies.isEmpty {
                        ForEach(session.activeAnomalies) { anomaly in
                            DCFWarningCard(
                                isCritical: anomaly.spec.isHighAlert && anomaly.currentValue >= anomaly.spec.triggerThreshold,
                                cause: "\(anomaly.spec.title) (\(String(format: "%.1f", anomaly.currentValue)))",
                                impact: anomaly.spec.recommendedAction,
                                actionTitle: nil,
                                palette: palette
                            )
                        }
                    }

                    let anomalySensors = Set(session.activeAnomalies.map(\.spec.sensorId))
                    let filteredBaselineAlerts = session.baselineAlerts.filter { !anomalySensors.contains($0.sensorId) }
                    if !filteredBaselineAlerts.isEmpty {
                        ForEach(filteredBaselineAlerts) { alert in
                            DCFWarningCard(
                                isCritical: alert.tier == .urgent,
                                cause: "\(alert.title) · \(alert.tier.rawValue)",
                                impact: "\(alert.message) \(alert.recommendedAction)",
                                actionTitle: nil,
                                palette: palette
                            )
                        }
                    }

                    if !session.activeAlertMessages.isEmpty {
                        ForEach(Array(session.activeAlertMessages.values), id: \.self) { msg in
                            DCFWarningCard(
                                isCritical: true,
                                cause: msg,
                                impact: "Sensor crossed configured safety threshold during this session.",
                                actionTitle: nil,
                                palette: palette
                            )
                        }
                    }

                    if session.lifecycleState.isReplaying {
                        replayStatusCard
                    }

                    pageSelector

                    if let page = session.currentPage {
                        if page.widgets.isEmpty {
                            DCFEmptyCard(
                                title: "No gauges on this page",
                                message: "Add a telemetry sensor to start monitoring on this page.",
                                actionTitle: "Add gauge",
                                palette: palette
                            ) {
                                showAddWidgetSheet = true
                            }
                        } else {
                            adaptiveBentoLayout(for: page)
                        }
                    }

                    if !session.lifecycleState.isLiveOrSimulated && !session.lifecycleState.isReplaying {
                        quickStartCard
                    }

                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.top, DCFSpacing.sm)
            }
            .background(palette.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $show3DCarSheet) {
                NavigationStack {
                    Car3DView(publisher: publisher, palette: palette)
                        .environmentObject(session)
                }
            }
            .sheet(item: $editingWidget) { widget in
                EditWidgetSheet(widget: widget, palette: palette) { updated in
                    updateWidget(updated)
                } onDelete: {
                    deleteWidget(widget)
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddWidgetSheet) {
                AddWidgetSheet(palette: palette) { newWidget in
                    addWidget(newWidget)
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddPageSheet) {
                AddPageSheet(palette: palette) { title, subtitle in
                    session.config.pages.append(DashboardPage(title: title, subtitle: subtitle, widgets: []))
                    session.activePageIndex = session.config.pages.count - 1
                }
            }
        }
    }

    private var headerBandSection: some View {
        let isLive = session.lifecycleState.isLiveOrSimulated
        let contextDim = isLive ? "\(session.baselineSummary.currentRegime.rawValue)," : "Offline standby,"
        let contextBright = isLive
            ? String(format: "%.0f Hz live capture", max(1, publisher.snapshot.samplingHz))
            : "connect an adapter or run simulator"

        return HStack(alignment: .top) {
            AldrinHeaderBand(
                lightLead: isLive ? "Live" : "Pulse",
                heavyFocus: isLive ? "telemetry" : "instrument",
                contextDim: contextDim,
                contextBright: contextBright,
                palette: palette
            )
            Spacer()
            HStack(spacing: DCFSpacing.xs) {
                DCFIconButton(systemName: "car.side", accessibilityLabelText: "Open 3D Elantra N view", palette: palette) {
                    show3DCarSheet = true
                }
                DCFIconButton(systemName: "arrow.counterclockwise", accessibilityLabelText: "Reset peak values", palette: palette) {
                    session.resetPeaks()
                }
                DCFIconButton(
                    systemName: session.isCustomisingDashboard ? "checkmark" : "pencil",
                    accessibilityLabelText: session.isCustomisingDashboard ? "Finish editing" : "Edit gauges",
                    palette: palette,
                    usesActionFill: session.isCustomisingDashboard
                ) {
                    session.isCustomisingDashboard.toggle()
                }
            }
        }
    }

    private var headerControlsRow: some View {
        HStack {
            ConnectionStatusPill(
                state: session.lifecycleState,
                samplingHz: publisher.snapshot.samplingHz,
                palette: palette
            ) {
                session.isShowingConnectionSheet = true
            }
            Spacer()
            if case .recording = session.lifecycleState {
                HStack(spacing: DCFSpacing.xs) {
                    AldrinPulseDot(color: palette.signalMark, size: 7, isAnimating: true)
                    Text("Recording")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink)
                }
                .padding(.horizontal, DCFSpacing.sm)
                .frame(minHeight: 30)
                .background(palette.surface, in: Capsule())
            }
        }
    }

    private var replayStatusCard: some View {
        HStack(spacing: DCFSpacing.sm) {
            Circle().fill(palette.info).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("Offline replay active")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                Text("Step \(replayController.currentStepIndex + 1) of \(max(1, replayController.steps.count))")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
            }
            Spacer()
            Button(replayController.isPlaying ? "Pause" : "Play") {
                if replayController.isPlaying { replayController.pause() } else { replayController.play() }
            }
            .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))

            Button("Exit") {
                Task { await session.exitReplay() }
            }
            .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
        }
        .padding(DCFSpacing.cardPad)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
    }

    private var pageSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DCFSpacing.xs) {
                ForEach(Array(session.config.pages.enumerated()), id: \.element.id) { idx, page in
                    let isSelected = idx == session.activePageIndex
                    Button {
                        guard session.activePageIndex != idx else { return }
                        AldrinHaptics.select()
                        withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                            session.activePageIndex = idx
                        }
                    } label: {
                        Text(page.title)
                            .font(DCFTypography.appBody)
                            .padding(.horizontal, DCFSpacing.md)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(palette.action)
                                        .matchedGeometryEffect(id: "dashPagePill", in: pageTabNS)
                                } else {
                                    Capsule()
                                        .fill(palette.glassFill)
                                }
                            }
                            .foregroundStyle(isSelected ? palette.onAction : palette.ink)
                    }
                    .buttonStyle(.plain)
                }

                if session.isCustomisingDashboard {
                    Button {
                        showAddPageSheet = true
                    } label: {
                        Label("Add page", systemImage: "plus")
                            .font(DCFTypography.appBody)
                            .padding(.horizontal, DCFSpacing.md)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background(palette.surface2, in: Capsule())
                            .foregroundStyle(palette.ink)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showAddWidgetSheet = true
                    } label: {
                        Label("Add gauge", systemImage: "plus.circle")
                            .font(DCFTypography.appBody)
                            .padding(.horizontal, DCFSpacing.md)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background(palette.surface2, in: Capsule())
                            .foregroundStyle(palette.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func adaptiveBentoLayout(for page: DashboardPage) -> some View {
        let heroWidget = page.widgets.first { $0.span >= 2 || $0.style == .heroArc } ?? page.widgets.first
        let remaining = page.widgets.filter { $0.id != heroWidget?.id }

        let speedSensor = session.sensor(for: "01:0D")
        let speedVal = publisher.snapshot.values["01:0D"]
        let speedDisplay = speedSensor.flatMap { s in speedVal.map { s.displayValue($0, unitSystem: session.config.unitSystem) } }
        let speedRange: ClosedRange<Double> = speedSensor?.displayRange(session.config.unitSystem) ?? (0.0...260.0)
        let speedProg = speedDisplay.map { ($0 - speedRange.lowerBound) / max(1, speedRange.upperBound - speedRange.lowerBound) } ?? 0

        return VStack(spacing: DCFSpacing.sm) {
            if let hero = heroWidget, let heroSensor = session.sensor(for: hero.sensorId) {
                GaugeCard(
                    widget: hero,
                    sensor: heroSensor,
                    rawValue: publisher.snapshot.values[heroSensor.id],
                    peakValue: publisher.snapshot.peaks[heroSensor.id],
                    history: publisher.snapshot.history[heroSensor.id] ?? [],
                    unitSystem: session.config.unitSystem,
                    palette: palette,
                    smoothGauges: session.config.theme.smoothGauges,
                    isCustomising: session.isCustomisingDashboard,
                    highlightSignal: true,
                    useMeshSurface: true,
                    cornerRadius: DCFRadius.lg,
                    onDrillDown: { show3DCarSheet = true }
                ) {
                    editingWidget = hero
                }
            }

            if !remaining.isEmpty {
                AldrinTray(palette: palette) {
                    // Top tray plate pairing live Dial instrument with the first non-hero gauge asymmetrically
                    if let speedSensor {
                        HStack(spacing: DCFSpacing.xs) {
                            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.sm) {
                                AldrinDial(
                                    progress: speedProg,
                                    valueWhole: speedDisplay.map { String(format: "%.0f", $0) } ?? "—",
                                    valueFraction: "",
                                    unit: speedSensor.displayUnit(session.config.unitSystem),
                                    minLabel: "0",
                                    midLabel: String(format: "%.0f", speedRange.upperBound / 2),
                                    maxLabel: String(format: "%.0f", speedRange.upperBound),
                                    footerLabel: session.config.theme.activeSignal.rawValue + " mode",
                                    palette: palette
                                )
                                .frame(height: 162)
                            }
                            .frame(maxWidth: .infinity)

                            if let firstSide = remaining.first, let sideSensor = session.sensor(for: firstSide.sensorId) {
                                GaugeCard(
                                    widget: firstSide,
                                    sensor: sideSensor,
                                    rawValue: publisher.snapshot.values[sideSensor.id],
                                    peakValue: publisher.snapshot.peaks[sideSensor.id],
                                    history: publisher.snapshot.history[sideSensor.id] ?? [],
                                    unitSystem: session.config.unitSystem,
                                    palette: palette,
                                    smoothGauges: session.config.theme.smoothGauges,
                                    isCustomising: session.isCustomisingDashboard,
                                    cornerRadius: DCFRadius.nestedInTray
                                ) {
                                    editingWidget = firstSide
                                }
                                .frame(width: 152)
                            }
                        }
                    }

                    let tail = Array(remaining.dropFirst(speedSensor != nil ? 1 : 0))
                    ForEach(Array(stride(from: 0, to: tail.count, by: 2)), id: \.self) { rowStart in
                        let w1 = tail[rowStart]
                        if rowStart + 1 < tail.count {
                            let w2 = tail[rowStart + 1]
                            let wideLeft = (rowStart % 4 == 0)
                            HStack(spacing: DCFSpacing.xs) {
                                if let s1 = session.sensor(for: w1.sensorId) {
                                    GaugeCard(
                                        widget: w1,
                                        sensor: s1,
                                        rawValue: publisher.snapshot.values[s1.id],
                                        peakValue: publisher.snapshot.peaks[s1.id],
                                        history: publisher.snapshot.history[s1.id] ?? [],
                                        unitSystem: session.config.unitSystem,
                                        palette: palette,
                                        smoothGauges: session.config.theme.smoothGauges,
                                        isCustomising: session.isCustomisingDashboard,
                                        cornerRadius: DCFRadius.nestedInTray
                                    ) {
                                        editingWidget = w1
                                    }
                                    .frame(maxWidth: wideLeft ? .infinity : 156)
                                }
                                if let s2 = session.sensor(for: w2.sensorId) {
                                    GaugeCard(
                                        widget: w2,
                                        sensor: s2,
                                        rawValue: publisher.snapshot.values[s2.id],
                                        peakValue: publisher.snapshot.peaks[s2.id],
                                        history: publisher.snapshot.history[s2.id] ?? [],
                                        unitSystem: session.config.unitSystem,
                                        palette: palette,
                                        smoothGauges: session.config.theme.smoothGauges,
                                        isCustomising: session.isCustomisingDashboard,
                                        cornerRadius: DCFRadius.nestedInTray
                                    ) {
                                        editingWidget = w2
                                    }
                                    .frame(maxWidth: wideLeft ? 156 : .infinity)
                                }
                            }
                        } else if let s1 = session.sensor(for: w1.sensorId) {
                            GaugeCard(
                                widget: w1,
                                sensor: s1,
                                rawValue: publisher.snapshot.values[s1.id],
                                peakValue: publisher.snapshot.peaks[s1.id],
                                history: publisher.snapshot.history[s1.id] ?? [],
                                unitSystem: session.config.unitSystem,
                                palette: palette,
                                smoothGauges: session.config.theme.smoothGauges,
                                isCustomising: session.isCustomisingDashboard,
                                cornerRadius: DCFRadius.nestedInTray
                            ) {
                                editingWidget = w1
                            }
                        }
                    }
                }
            }
        }
    }

    private var quickStartCard: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                Text("Ready to record")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                Text("Live or simulated drives record original adapter bytes locally for replay.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)
                HStack(spacing: DCFSpacing.sm) {
                    Button("Connect") {
                        session.isShowingConnectionSheet = true
                    }
                    .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))

                    Button("Simulate") {
                        Task { await session.startSimulator() }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                }
                .padding(.top, DCFSpacing.xxs)
            }
        }
    }

    private func addWidget(_ widget: DashboardWidget) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        session.config.pages[session.activePageIndex].widgets.append(widget)
    }

    private func updateWidget(_ widget: DashboardWidget) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        if let idx = session.config.pages[session.activePageIndex].widgets.firstIndex(where: { $0.id == widget.id }) {
            session.config.pages[session.activePageIndex].widgets[idx] = widget
        }
    }

    private func deleteWidget(_ widget: DashboardWidget) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        session.config.pages[session.activePageIndex].widgets.removeAll { $0.id == widget.id }
    }
}

private struct EditWidgetSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    @State var widget: DashboardWidget
    let palette: DCFPalette
    var onSave: (DashboardWidget) -> Void
    var onDelete: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Sensor") {
                    Picker("Sensor", selection: $widget.sensorId) {
                        ForEach(session.allSensors) { s in Text("\(s.name) (\(s.id))").tag(s.id) }
                    }
                    TextField("Custom label (optional)", text: Binding(
                        get: { widget.customLabel ?? "" },
                        set: { widget.customLabel = $0.isEmpty ? nil : $0 }
                    ))
                }
                Section("Appearance") {
                    Picker("Style", selection: $widget.style) {
                        ForEach(WidgetStyle.allCases) { st in Text(st.rawValue).tag(st) }
                    }
                    Picker("Width", selection: $widget.span) {
                        Text("Standard").tag(1)
                        Text("Full width").tag(2)
                    }
                    Toggle("Show peak hold", isOn: $widget.showPeak)
                }
                Section {
                    Button("Remove gauge", role: .destructive) {
                        AldrinHaptics.tap()
                        onDelete()
                        dismiss()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Edit gauge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { AldrinHaptics.tap(); onSave(widget); dismiss() }
                }
            }
        }
    }
}

private struct AddWidgetSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    let palette: DCFPalette
    @State private var selectedSensorId: String = "01:0C"
    @State private var style: WidgetStyle = .arc
    @State private var span: Int = 1
    var onAdd: (DashboardWidget) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sensor", selection: $selectedSensorId) {
                    ForEach(session.allSensors) { s in Text("\(s.name) [\(s.id)]").tag(s.id) }
                }
                Picker("Style", selection: $style) {
                    ForEach(WidgetStyle.allCases) { st in Text(st.rawValue).tag(st) }
                }
                Picker("Width", selection: $span) {
                    Text("Standard").tag(1)
                    Text("Full width").tag(2)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Add gauge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
                        AldrinHaptics.tap()
                        onAdd(DashboardWidget(sensorId: selectedSensorId, style: style, span: span))
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct AddPageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let palette: DCFPalette
    @State private var title = ""
    @State private var subtitle = ""
    var onAdd: (String, String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Page title", text: $title)
                TextField("Subtitle (optional)", text: $subtitle)
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("New dashboard page")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create") {
                        AldrinHaptics.tap()
                        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        onAdd(clean.isEmpty ? "Custom" : clean, subtitle)
                        dismiss()
                    }
                }
            }
        }
    }
}
