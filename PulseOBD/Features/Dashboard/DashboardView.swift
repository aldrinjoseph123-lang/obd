import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette
    var onOpenSensorInGraphs: ((String) -> Void)? = nil

    private enum DashSheet: Identifiable {
        case detail(DashboardWidget)
        case edit(DashboardWidget)
        case addGauge
        case pageSettings

        var id: String {
            switch self {
            case .detail(let w): return "detail_\(w.id)"
            case .edit(let w): return "edit_\(w.id)"
            case .addGauge: return "addGauge"
            case .pageSettings: return "pageSettings"
            }
        }
    }

    @State private var activeSheet: DashSheet?
    @State private var pendingSheet: DashSheet?
    @State private var showAddPagePrompt = false
    @State private var newPageTitle = ""
    @Namespace private var pageTabNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                summaryTelemetryStrip

                alertAndReplayBanners

                pageSelectorRow

                if let page = session.currentPage {
                    if page.widgets.isEmpty {
                        DCFEmptyCard(
                            title: "No gauges on this page",
                            message: "Add a telemetry sensor to start monitoring on this page.",
                            actionTitle: "Add gauge",
                            palette: palette
                        ) {
                            activeSheet = .addGauge
                        }
                    } else {
                        adaptiveBentoGrid(for: page)
                    }

                    if session.isCustomisingDashboard {
                        addGaugeButtonRow
                    }
                }

                Color.clear
                    .frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(item: $activeSheet, onDismiss: {
            if let next = pendingSheet {
                pendingSheet = nil
                activeSheet = next
            }
        }) { sheet in
            switch sheet {
            case .detail(let widget):
                PulseTileDetailSheet(
                    publisher: publisher,
                    widget: widget,
                    palette: palette,
                    onEdit: {
                        pendingSheet = .edit(widget)
                    },
                    onOpenInGraph: { sensorId in onOpenSensorInGraphs?(sensorId) }
                )
                .environmentObject(session)
            case .edit(let widget):
                PulseEditGaugeSheet(
                    widget: widget,
                    pageColumns: session.currentPage?.columns ?? 2,
                    palette: palette,
                    onSave: { saveEditedWidget($0) },
                    onDelete: { deleteWidget(widget) }
                )
                .environmentObject(session)
            case .addGauge:
                PulseSensorPickerSheet(
                    title: "Add gauge",
                    multiSelect: true,
                    initialSelection: [],
                    palette: palette
                ) { selectedIds in
                    addGauges(selectedIds)
                }
                .environmentObject(session)
            case .pageSettings:
                if let page = session.currentPage {
                    PulsePageSettingsSheet(
                        page: page,
                        pageIndex: session.activePageIndex,
                        palette: palette
                    )
                    .environmentObject(session)
                }
            }
        }
        .alert("New page", isPresented: $showAddPagePrompt) {
            TextField("Page name", text: $newPageTitle)
            Button("Cancel", role: .cancel) { newPageTitle = "" }
            Button("Add") {
                let clean = newPageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = clean.isEmpty ? "Page \(session.config.pages.count + 1)" : clean
                session.config.pages.append(
                    DashboardPage(id: "page_\(UUID().uuidString.prefix(6))", title: title, columns: 2, widgets: [])
                )
                session.activePageIndex = session.config.pages.count - 1
                newPageTitle = ""
            }
        }
    }

    // MARK: - 4-Column Summary Capsule (`Link | Battery | Coolant | Rate`)

    private var summaryTelemetryStrip: some View {
        PulseGlassCard(palette: palette, cornerRadius: 20, padding: 0) {
            HStack(spacing: 0) {
                stripColumn("Link", value: linkLabel)
                stripDivider
                stripColumn("Battery", value: formattedMetric("01:42", suffix: "V"))
                stripDivider
                stripColumn("Coolant", value: formattedMetric("01:05", suffix: "°C"))
                stripDivider
                stripColumn(
                    "Rate",
                    value: session.lifecycleState.isLiveOrSimulated
                        ? "\(Int(publisher.snapshot.samplingHz.rounded())) Hz"
                        : "—"
                )
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
        }
    }

    private func stripColumn(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DCFTypography.urbanist(11, weight: .regular))
                .foregroundStyle(palette.ink2)
            Text(value)
                .font(DCFTypography.urbanist(13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(value == "—" || value == "Car off" ? palette.ink : palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    private var stripDivider: some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: 1, height: 24)
            .padding(.horizontal, 2)
    }

    private var linkLabel: String {
        switch session.lifecycleState {
        case .idle: return "Car off"
        case .scanning: return "Scanning"
        case .connecting: return "Linking"
        case .connected(let name): return name
        case .recording(_, let kind): return kind == .simulator ? "Simulator" : "Live"
        case .interrupted: return "Paused"
        case .replaying: return "Replay"
        case .error: return "Error"
        }
    }

    private func formattedMetric(_ sensorId: String, suffix: String) -> String {
        guard let raw = publisher.snapshot.values[sensorId],
              let sensor = session.sensor(for: sensorId) else { return "—" }
        let units = session.config.activeUnits
        let formatted = sensor.formatValue(raw, units: units)
        let unit = sensor.displayUnit(units)
        return "\(formatted) \(unit.isEmpty ? suffix : unit)"
    }

    // MARK: - Banners (Recovery / Alerts / Replay)

    @ViewBuilder
    private var alertAndReplayBanners: some View {
        if let banner = session.recoveredAlertBanner {
            DCFWarningCard(
                isCritical: false,
                cause: "Previous session interrupted",
                impact: banner,
                actionTitle: nil,
                palette: palette
            )
        }

        ForEach(session.activeAnomalies) { anomaly in
            DCFWarningCard(
                isCritical: anomaly.spec.isHighAlert && anomaly.currentValue >= anomaly.spec.triggerThreshold,
                cause: "\(anomaly.spec.title) (\(String(format: "%.1f", anomaly.currentValue)))",
                impact: anomaly.spec.recommendedAction,
                actionTitle: nil,
                palette: palette
            )
        }

        let anomalySensors = Set(session.activeAnomalies.map(\.spec.sensorId))
        ForEach(session.baselineAlerts.filter { !anomalySensors.contains($0.sensorId) }) { alert in
            DCFWarningCard(
                isCritical: alert.tier == .urgent,
                cause: "\(alert.title) · \(alert.tier.rawValue)",
                impact: "\(alert.message) \(alert.recommendedAction)",
                actionTitle: nil,
                palette: palette
            )
        }

        ForEach(Array(session.activeAlertMessages.values), id: \.self) { msg in
            DCFWarningCard(
                isCritical: true,
                cause: msg,
                impact: "Sensor crossed configured safety threshold during this session.",
                actionTitle: nil,
                palette: palette
            )
        }

        if session.lifecycleState.isReplaying {
            replayStatusCard
        }
    }

    private var replayStatusCard: some View {
        PulseGlassCard(palette: palette, cornerRadius: 16, padding: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Offline replay active")
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)
                    Text("Step \(replayController.currentStepIndex + 1) of \(max(1, replayController.steps.count))")
                        .font(DCFTypography.appBody)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink2)
                }
                Spacer()
                Button(replayController.isPlaying ? "Pause" : "Play") {
                    AldrinHaptics.tap()
                    replayController.isPlaying ? replayController.pause() : replayController.play()
                }
                .font(DCFTypography.buttonLabel)
                .foregroundStyle(palette.onAction)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(Capsule().fill(palette.action))

                Button("Stop") {
                    AldrinHaptics.tap()
                    Task { await session.exitReplay() }
                }
                .font(DCFTypography.appBody)
                .foregroundStyle(palette.danger)
                .padding(.leading, 8)
            }
        }
    }

    // MARK: - Page Selector Strip + Edit Controls (`dashboard-customise-1.png`)

    private var pageSelectorRow: some View {
        let isN = palette.driveMode == .n
        return HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(session.config.pages.enumerated()), id: \.element.id) { idx, page in
                        let selected = idx == session.activePageIndex
                        Button {
                            AldrinHaptics.tap()
                            withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                                session.activePageIndex = idx
                            }
                        } label: {
                            Text(isN ? page.title.uppercased() : page.title)
                                .font(DCFTypography.urbanist(isN ? 12 : 13, weight: selected ? .medium : .regular))
                                .tracking(isN ? 0.6 : 0)
                                .foregroundStyle(selected ? palette.ink : palette.ink2)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background {
                                    if selected {
                                        PulseCardShape(isChamfered: isN, cornerRadius: 999)
                                            .fill(palette.glassFill)
                                            .overlay(
                                                PulseCardShape(isChamfered: isN, cornerRadius: 999)
                                                    .stroke(palette.glassEdge, lineWidth: 1.0)
                                            )
                                            .matchedGeometryEffect(id: "dashPagePill", in: pageTabNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if session.isCustomisingDashboard {
                HStack(spacing: 6) {
                    roundIconBtn(systemName: "slider.horizontal.3", label: "Page settings") {
                        activeSheet = .pageSettings
                    }
                    roundIconBtn(systemName: "plus", label: "Add page") {
                        showAddPagePrompt = true
                    }
                    Button {
                        AldrinHaptics.tap()
                        withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                            session.isCustomisingDashboard = false
                        }
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.onAction)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(palette.action))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Done editing dashboard")
                }
            } else {
                roundIconBtn(systemName: "pencil", label: "Customise dashboard") {
                    withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                        session.isCustomisingDashboard = true
                    }
                }
            }
        }
    }

    private func roundIconBtn(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        let isN = palette.driveMode == .n
        return Button {
            AldrinHaptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(width: 36, height: 36)
                .background(
                    PulseCardShape(isChamfered: isN, cornerRadius: 999)
                        .fill(palette.glassFill)
                )
                .overlay(
                    PulseCardShape(isChamfered: isN, cornerRadius: 999)
                        .stroke(palette.glassEdge, lineWidth: 0.9)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Multi-Column Bento Grid (`1..4` columns + span support)

    private enum GridRowItem: Identifiable {
        case singleRow([DashboardWidget])
        var id: String {
            switch self {
            case .singleRow(let arr): return arr.map(\.id).joined(separator: "_")
            }
        }
    }

    @ViewBuilder
    private func adaptiveBentoGrid(for page: DashboardPage) -> some View {
        let baseCols = max(1, min(4, page.columns))
        let maxCols = (vSizeClass == .compact || hSizeClass == .regular)
            ? max(3, min(4, baseCols + 1))
            : baseCols
        let rows = packWidgetsIntoRows(page.widgets, columns: maxCols)

        VStack(spacing: 10) {
            ForEach(rows) { row in
                if case .singleRow(let items) = row {
                    if items.count == 1 && (items[0].span >= maxCols || maxCols == 1) {
                        widgetCard(items[0], in: page, compact: false)
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(items) { w in
                                widgetCard(w, in: page, compact: maxCols >= 3)
                                    .frame(maxWidth: .infinity)
                            }
                            if items.count < maxCols && items.map({ min($0.span, maxCols) }).reduce(0, +) < maxCols {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
    }

    private func packWidgetsIntoRows(_ widgets: [DashboardWidget], columns: Int) -> [GridRowItem] {
        var result: [GridRowItem] = []
        var buffer: [DashboardWidget] = []
        var usedCols = 0

        for w in widgets {
            let wSpan = max(1, min(columns, w.span))
            if wSpan >= columns {
                if !buffer.isEmpty {
                    result.append(.singleRow(buffer))
                    buffer.removeAll()
                    usedCols = 0
                }
                result.append(.singleRow([w]))
            } else {
                if usedCols + wSpan > columns {
                    result.append(.singleRow(buffer))
                    buffer = [w]
                    usedCols = wSpan
                } else {
                    buffer.append(w)
                    usedCols += wSpan
                    if usedCols >= columns {
                        result.append(.singleRow(buffer))
                        buffer.removeAll()
                        usedCols = 0
                    }
                }
            }
        }
        if !buffer.isEmpty {
            result.append(.singleRow(buffer))
        }
        return result
    }

    @ViewBuilder
    private func widgetCard(_ widget: DashboardWidget, in page: DashboardPage, compact: Bool) -> some View {
        if let sensor = session.sensor(for: widget.sensorId) {
            let idx = page.widgets.firstIndex(where: { $0.id == widget.id })
            GaugeCard(
                widget: widget,
                sensor: sensor,
                rawValue: publisher.snapshot.values[widget.sensorId],
                peakValue: publisher.snapshot.peaks[widget.sensorId],
                history: publisher.snapshot.history[widget.sensorId] ?? [],
                unitSystem: session.config.unitSystem,
                units: session.config.activeUnits,
                palette: palette,
                smoothGauges: session.config.theme.smoothGauges,
                isCustomising: session.isCustomisingDashboard,
                isCompact: compact,
                onMoveBack: (idx != nil && idx! > 0) ? { moveWidget(widget, offset: -1) } : nil,
                onMoveForward: (idx != nil && idx! < page.widgets.count - 1) ? { moveWidget(widget, offset: 1) } : nil,
                onDrillDown: { activeSheet = .detail(widget) },
                onEdit: { activeSheet = .edit(widget) }
            )
        }
    }

    private var addGaugeButtonRow: some View {
        Button {
            AldrinHaptics.tap()
            activeSheet = .addGauge
        } label: {
            PulseGlassCard(palette: palette, cornerRadius: 18, padding: 14) {
                HStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "plus")
                    Text("Add gauge")
                    Spacer()
                }
                .font(DCFTypography.urbanist(15, weight: .medium))
                .foregroundStyle(palette.ink)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Page / Widget Mutations

    private func saveEditedWidget(_ updated: DashboardWidget) {
        guard session.config.pages.indices.contains(session.activePageIndex),
              let idx = session.config.pages[session.activePageIndex].widgets.firstIndex(where: { $0.id == updated.id }) else { return }
        session.config.pages[session.activePageIndex].widgets[idx] = updated
    }

    private func deleteWidget(_ widget: DashboardWidget) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        session.config.pages[session.activePageIndex].widgets.removeAll { $0.id == widget.id }
    }

    private func moveWidget(_ widget: DashboardWidget, offset: Int) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        var list = session.config.pages[session.activePageIndex].widgets
        guard let i = list.firstIndex(where: { $0.id == widget.id }) else { return }
        let target = i + offset
        guard list.indices.contains(target) else { return }
        list.swapAt(i, target)
        session.config.pages[session.activePageIndex].widgets = list
    }

    private func addGauges(_ sensorIds: [String]) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        for sid in sensorIds {
            session.config.pages[session.activePageIndex].widgets.append(
                DashboardWidget(sensorId: sid, style: .arc, span: 1, showPeak: true)
            )
        }
    }
}
