import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @ObservedObject var replayController: ReplayController

    @State private var editingWidget: DashboardWidget?
    @State private var showAddWidgetSheet = false
    @State private var showAddPageSheet = false
    @State private var show3DCarSheet = false

    private var theme: DriveTheme { session.config.theme.driveTheme }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    headerStatusRow

                    if let banner = session.recoveredAlertBanner {
                        bannerCard(banner, color: .orange)
                    }

                    if !session.activeAlertMessages.isEmpty {
                        ForEach(Array(session.activeAlertMessages.values), id: \.self) { msg in
                            bannerCard(msg, color: .red)
                        }
                    }

                    if session.lifecycleState.isReplaying {
                        replayBanner
                    }

                    pageSelector

                    if let page = session.currentPage {
                        if page.widgets.isEmpty {
                            emptyPageCard
                        } else {
                            adaptiveGrid(for: page)
                        }
                    }

                    if !session.lifecycleState.isLiveOrSimulated && !session.lifecycleState.isReplaying {
                        quickStartCard
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 20)
            }
            .background(PulseSurface.groupedBackground)
            .navigationTitle("Dashboard")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        show3DCarSheet = true
                    } label: {
                        Image(systemName: "car.side.fill")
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
                Car3DView(publisher: publisher)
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
                accent: theme.primaryAccent
            ) {
                session.isShowingConnectionSheet = true
            }
            Spacer()
            if case .recording = session.lifecycleState {
                DiagnosticBadge(title: "REC", color: .red)
            }
        }
    }

    private func bannerCard(_ text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(color)
            Text(text)
                .font(.footnote.weight(.semibold))
            Spacer()
        }
        .padding(12)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private var replayBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.circle.fill")
                .foregroundStyle(.purple)
            VStack(alignment: .leading, spacing: 2) {
                Text("Offline Replay Active")
                    .font(.subheadline.weight(.bold))
                Text("Step \(replayController.currentStepIndex + 1) of \(max(1, replayController.steps.count))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(replayController.isPlaying ? "Pause" : "Play") {
                if replayController.isPlaying { replayController.pause() } else { replayController.play() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .controlSize(.small)

            Button("Exit") {
                Task { await session.exitReplay() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    private var pageSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(session.config.pages.enumerated()), id: \.element.id) { idx, page in
                    Button {
                        session.activePageIndex = idx
                    } label: {
                        Text(page.title)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(
                                idx == session.activePageIndex ? theme.primaryAccent.opacity(0.2) : PulseSurface.cardBackground,
                                in: Capsule()
                            )
                            .foregroundStyle(idx == session.activePageIndex ? theme.primaryAccent : .primary)
                    }
                    .buttonStyle(.plain)
                }

                if session.isCustomisingDashboard {
                    Button {
                        showAddPageSheet = true
                    } label: {
                        Label("Page", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(PulseSurface.cardBackground, in: Capsule())
                    }

                    Button {
                        showAddWidgetSheet = true
                    } label: {
                        Label("Gauge", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(theme.primaryAccent.opacity(0.2), in: Capsule())
                    }
                }
            }
        }
    }

    private var emptyPageCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.largeTitle)
                .foregroundStyle(theme.primaryAccent)
            Text("No gauges on this page")
                .font(.headline)
            Button("Add Gauge") {
                showAddWidgetSheet = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(PulseSurface.cardBackground, in: RoundedRectangle(cornerRadius: 16))
    }

    private func adaptiveGrid(for page: DashboardPage) -> some View {
        let heroWidgets = page.widgets.filter { $0.span >= 2 || $0.style == .heroArc }
        let gridWidgets = page.widgets.filter { $0.span == 1 && $0.style != .heroArc }

        return VStack(spacing: 12) {
            ForEach(heroWidgets) { widget in
                if let sensor = session.sensor(for: widget.sensorId) {
                    GaugeCard(
                        widget: widget,
                        sensor: sensor,
                        rawValue: publisher.snapshot.values[sensor.id],
                        peakValue: publisher.snapshot.peaks[sensor.id],
                        history: publisher.snapshot.history[sensor.id] ?? [],
                        unitSystem: session.config.unitSystem,
                        themePrefs: session.config.theme,
                        isCustomising: session.isCustomisingDashboard
                    ) {
                        editingWidget = widget
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                ForEach(gridWidgets) { widget in
                    if let sensor = session.sensor(for: widget.sensorId) {
                        GaugeCard(
                            widget: widget,
                            sensor: sensor,
                            rawValue: publisher.snapshot.values[sensor.id],
                            peakValue: publisher.snapshot.peaks[sensor.id],
                            history: publisher.snapshot.history[sensor.id] ?? [],
                            unitSystem: session.config.unitSystem,
                            themePrefs: session.config.theme,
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
        VStack(alignment: .leading, spacing: 10) {
            Text("Ready to record telemetry")
                .font(.headline)
            Text("Every live or simulator session writes raw BLE/ELM327 frames and decoded samples continuously so you can inspect and replay trips offline.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Connect BLE Adapter") {
                    session.isShowingConnectionSheet = true
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.primaryAccent)

                Button("Try Simulator") {
                    Task { await session.startSimulator() }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PulseSurface.cardBackground, in: RoundedRectangle(cornerRadius: 16))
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
                        ForEach(session.allSensors) { s in
                            Text("\(s.name) (\(s.id))").tag(s.id)
                        }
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
            .navigationTitle("Edit Gauge")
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
                    ForEach(session.allSensors) { s in
                        Text("\(s.name) [\(s.id)]").tag(s.id)
                    }
                }
                Picker("Style", selection: $style) {
                    ForEach(WidgetStyle.allCases) { st in Text(st.rawValue).tag(st) }
                }
                Picker("Width", selection: $span) {
                    Text("Standard").tag(1)
                    Text("Full width").tag(2)
                }
            }
            .navigationTitle("Add Gauge")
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
            .navigationTitle("New Dashboard Page")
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
