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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    headerStatusRow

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
                            adaptiveGrid(for: page)
                        }
                    }

                    if !session.lifecycleState.isLiveOrSimulated && !session.lifecycleState.isReplaying {
                        quickStartCard
                    }
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.bottom, DCFSpacing.lg)
            }
            .background(palette.bg)
            .navigationTitle("Dashboard")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        show3DCarSheet = true
                    } label: {
                        Image(systemName: "car.side")
                    }
                    .accessibilityLabel("Open 3D Elantra N view")

                    Button {
                        session.resetPeaks()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("Reset peak values")

                    Button(session.isCustomisingDashboard ? "Done" : "Edit") {
                        session.isCustomisingDashboard.toggle()
                    }
                }
            }
            .sheet(isPresented: $show3DCarSheet) {
                Car3DView(publisher: publisher, palette: palette)
                    .environmentObject(session)
            }
            .sheet(item: $editingWidget) { widget in
                EditWidgetSheet(widget: widget) { updated in
                    updateWidget(updated)
                } onDelete: {
                    deleteWidget(widget)
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddWidgetSheet) {
                AddWidgetSheet { newWidget in
                    addWidget(newWidget)
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddPageSheet) {
                AddPageSheet { title, subtitle in
                    session.config.pages.append(DashboardPage(title: title, subtitle: subtitle, widgets: []))
                    session.activePageIndex = session.config.pages.count - 1
                }
            }
        }
    }

    private var headerStatusRow: some View {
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
                DiagnosticBadge(title: "Recording", icon: "record.circle", color: palette.danger)
            }
        }
    }

    private var replayStatusCard: some View {
        HStack(spacing: DCFSpacing.sm) {
            Image(systemName: "play.circle")
                .font(.system(size: 18))
                .foregroundStyle(palette.info)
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
        .padding(DCFSpacing.md)
        .background(palette.info.opacity(0.10), in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous)
                .stroke(palette.info.opacity(0.30), lineWidth: DCFRadius.borderWidth)
        )
    }

    private var pageSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DCFSpacing.xs) {
                ForEach(Array(session.config.pages.enumerated()), id: \.element.id) { idx, page in
                    let isSelected = idx == session.activePageIndex
                    Button {
                        session.activePageIndex = idx
                    } label: {
                        Text(page.title)
                            .font(DCFTypography.body)
                            .padding(.horizontal, DCFSpacing.md)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background(isSelected ? palette.accent : palette.surface, in: Capsule())
                            .foregroundStyle(isSelected ? palette.onAccent : palette.ink)
                            .overlay(
                                Capsule().stroke(isSelected ? Color.clear : palette.line, lineWidth: DCFRadius.borderWidth)
                            )
                    }
                    .buttonStyle(.plain)
                }

                if session.isCustomisingDashboard {
                    Button {
                        showAddPageSheet = true
                    } label: {
                        Label("Add page", systemImage: "plus")
                            .font(DCFTypography.body)
                            .padding(.horizontal, DCFSpacing.sm)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background(palette.surface2, in: Capsule())
                            .foregroundStyle(palette.ink)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showAddWidgetSheet = true
                    } label: {
                        Label("Add gauge", systemImage: "plus.circle")
                            .font(DCFTypography.body)
                            .padding(.horizontal, DCFSpacing.sm)
                            .frame(minHeight: DCFSpacing.touchTargetMin)
                            .background(palette.surface2, in: Capsule())
                            .foregroundStyle(palette.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func adaptiveGrid(for page: DashboardPage) -> some View {
        let heroWidgets = page.widgets.filter { $0.span >= 2 || $0.style == .heroArc }
        let gridWidgets = page.widgets.filter { $0.span == 1 && $0.style != .heroArc }

        return VStack(spacing: DCFSpacing.sm) {
            ForEach(heroWidgets) { widget in
                if let sensor = session.sensor(for: widget.sensorId) {
                    GaugeCard(
                        widget: widget,
                        sensor: sensor,
                        rawValue: publisher.snapshot.values[sensor.id],
                        peakValue: publisher.snapshot.peaks[sensor.id],
                        history: publisher.snapshot.history[sensor.id] ?? [],
                        unitSystem: session.config.unitSystem,
                        palette: palette,
                        smoothGauges: session.config.theme.smoothGauges,
                        isCustomising: session.isCustomisingDashboard
                    ) {
                        editingWidget = widget
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: DCFSpacing.sm)], spacing: DCFSpacing.sm) {
                ForEach(gridWidgets) { widget in
                    if let sensor = session.sensor(for: widget.sensorId) {
                        GaugeCard(
                            widget: widget,
                            sensor: sensor,
                            rawValue: publisher.snapshot.values[sensor.id],
                            peakValue: publisher.snapshot.peaks[sensor.id],
                            history: publisher.snapshot.history[sensor.id] ?? [],
                            unitSystem: session.config.unitSystem,
                            palette: palette,
                            smoothGauges: session.config.theme.smoothGauges,
                            isCustomising: session.isCustomisingDashboard
                        ) {
                            editingWidget = widget
                        }
                    }
                }
            }
        }
    }

    private var quickStartCard: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            Text("Ready to record telemetry")
                .font(DCFTypography.cardTitle)
                .foregroundStyle(palette.ink)
            Text("Every live or simulated session captures original adapter bytes and decoded samples locally for offline replay.")
                .font(DCFTypography.body)
                .foregroundStyle(palette.ink2)
            HStack(spacing: DCFSpacing.sm) {
                Button("Connect adapter") {
                    session.isShowingConnectionSheet = true
                }
                .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))

                Button("Start simulator") {
                    Task { await session.startSimulator() }
                }
                .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
            }
            .padding(.top, DCFSpacing.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DCFSpacing.md)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous)
                .stroke(palette.line, lineWidth: DCFRadius.borderWidth)
        )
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
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit gauge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { onSave(widget); dismiss() }
                }
            }
        }
    }
}

private struct AddWidgetSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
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
            .navigationTitle("Add gauge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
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
    @State private var title = ""
    @State private var subtitle = ""
    var onAdd: (String, String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Page title", text: $title)
                TextField("Subtitle (optional)", text: $subtitle)
            }
            .navigationTitle("New dashboard page")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create") {
                        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        onAdd(clean.isEmpty ? "Custom" : clean, subtitle)
                        dismiss()
                    }
                }
            }
        }
    }
}
