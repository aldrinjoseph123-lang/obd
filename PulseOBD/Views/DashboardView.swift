import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingWidget: DashboardWidget?
    @State private var showAddWidgetSheet = false
    @State private var showAddPageSheet = false
    @State private var showLiveGraphSheet = false

    private var theme: DriveTheme { store.config.theme.driveTheme }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [theme.backgroundTop, theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar

                if !store.activeAlertMessages.isEmpty {
                    activeAlertBanner
                }

                pageSelector

                if let page = store.currentPage {
                    ScrollView {
                        VStack(spacing: 12) {
                            if page.widgets.isEmpty {
                                emptyPageCard
                            } else {
                                widgetGrid(for: page)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 22)
                    }
                }
            }
        }
        .sheet(item: $editingWidget) { widget in
            EditWidgetSheet(widget: widget) { updated in
                updateWidget(updated)
            } onDelete: {
                deleteWidget(widget)
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showAddWidgetSheet) {
            AddWidgetSheet { newWidget in
                addWidget(newWidget)
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showAddPageSheet) {
            AddPageSheet { title, subtitle in
                store.config.pages.append(DashboardPage(title: title, subtitle: subtitle, widgets: []))
                store.activePageIndex = store.config.pages.count - 1
            }
        }
        .sheet(isPresented: $showLiveGraphSheet) {
            LiveGraphSheet()
                .environmentObject(store)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if store.config.theme.nBranding {
                        Text("N")
                            .font(.urbanist(14, weight: .black, italic: true))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.secondaryAccent, in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(.white)
                    }
                    Text("PulseOBD")
                        .font(.urbanist(20, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text(store.currentPage?.subtitle ?? "Only sensors on screen are polled")
                    .font(.urbanist(12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))
            }

            Spacer()

            Button {
                showLiveGraphSheet = true
            } label: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 16, weight: .semibold))
                    .padding(9)
                    .background(theme.glassFill, in: Circle())
                    .overlay(Circle().stroke(theme.glassBorder, lineWidth: 1))
                    .foregroundStyle(.white)
            }

            Button {
                store.resetPeaks()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(9)
                    .background(theme.glassFill, in: Circle())
                    .overlay(Circle().stroke(theme.glassBorder, lineWidth: 1))
                    .foregroundStyle(.white)
            }

            Button {
                store.isCustomisingDashboard.toggle()
            } label: {
                Text(store.isCustomisingDashboard ? "Done" : "Customise")
                    .font(.urbanist(13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(store.isCustomisingDashboard ? theme.primaryAccent : theme.glassFill, in: Capsule())
                    .overlay(Capsule().stroke(theme.glassBorder, lineWidth: 1))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var activeAlertBanner: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(store.activeAlertMessages.values), id: \.self) { msg in
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(.urbanist(12, weight: .bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.red.opacity(0.85), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var pageSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(store.config.pages.enumerated()), id: \.element.id) { idx, page in
                    Button {
                        store.activePageIndex = idx
                    } label: {
                        Text(page.title)
                            .font(.urbanist(13, weight: .bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                idx == store.activePageIndex ? theme.primaryAccent.opacity(0.28) : theme.glassFill,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(idx == store.activePageIndex ? theme.primaryAccent : theme.glassBorder, lineWidth: 1)
                            )
                            .foregroundStyle(idx == store.activePageIndex ? Color.white : Color.white.opacity(0.65))
                    }
                }

                if store.isCustomisingDashboard {
                    Button {
                        showAddPageSheet = true
                    } label: {
                        Label("Add page", systemImage: "plus")
                            .font(.urbanist(12, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(theme.glassFill, in: Capsule())
                            .overlay(Capsule().stroke(theme.glassBorder, lineWidth: 1))
                            .foregroundStyle(theme.primaryAccent)
                    }

                    Button {
                        showAddWidgetSheet = true
                    } label: {
                        Label("Add gauge", systemImage: "plus.circle.fill")
                            .font(.urbanist(12, weight: .bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(theme.primaryAccent.opacity(0.22), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var emptyPageCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: 36))
                .foregroundStyle(theme.primaryAccent)
            Text("Add gauges to this page in Customise")
                .font(.urbanist(15, weight: .semibold))
                .foregroundStyle(.white)
            Button("Add gauge") {
                showAddWidgetSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.primaryAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(theme.glassFill, in: RoundedRectangle(cornerRadius: 20))
    }

    private func widgetGrid(for page: DashboardPage) -> some View {
        let rows = buildRows(from: page.widgets)
        return VStack(spacing: 12) {
            ForEach(rows.indices, id: \.self) { rIdx in
                let row = rows[rIdx]
                HStack(spacing: 12) {
                    ForEach(row) { widget in
                        if let sensor = store.sensor(for: widget.sensorId) {
                            GaugeWidgetView(
                                widget: widget,
                                sensor: sensor,
                                rawValue: store.values[sensor.id],
                                peakValue: store.peaks[sensor.id],
                                history: store.history[sensor.id] ?? [],
                                unitSystem: store.config.unitSystem,
                                themePrefs: store.config.theme,
                                isCustomising: store.isCustomisingDashboard
                            ) {
                                editingWidget = widget
                            }
                        }
                    }
                    if row.count == 1 && row[0].span == 1 {
                        Color.clear.frame(maxWidth: .infinity, minHeight: 1)
                    }
                }
            }

            if !store.ble.connectionState.isConnectedOrDemo {
                noCarBanner
            }
        }
    }

    private var noCarBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.title3)
                .foregroundStyle(theme.primaryAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text("No car handy?")
                    .font(.urbanist(14, weight: .bold))
                    .foregroundStyle(.white)
                Text("Connect a BLE ELM327 scanner or try the simulated Elantra N demo.")
                    .font(.urbanist(12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            Spacer()
            Button("Demo") {
                store.startDemo()
            }
            .font(.urbanist(13, weight: .bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(theme.primaryAccent, in: Capsule())
            .foregroundStyle(.black)
        }
        .padding(14)
        .background(theme.glassFill, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.glassBorder, lineWidth: 1))
    }

    private func buildRows(from widgets: [DashboardWidget]) -> [[DashboardWidget]] {
        var rows: [[DashboardWidget]] = []
        var pendingHalf: DashboardWidget?
        for w in widgets {
            if w.span >= 2 || w.style == .heroArc {
                if let half = pendingHalf {
                    rows.append([half])
                    pendingHalf = nil
                }
                rows.append([w])
            } else if let half = pendingHalf {
                rows.append([half, w])
                pendingHalf = nil
            } else {
                pendingHalf = w
            }
        }
        if let half = pendingHalf {
            rows.append([half])
        }
        return rows
    }

    private func addWidget(_ widget: DashboardWidget) {
        guard store.config.pages.indices.contains(store.activePageIndex) else { return }
        store.config.pages[store.activePageIndex].widgets.append(widget)
    }

    private func updateWidget(_ widget: DashboardWidget) {
        guard store.config.pages.indices.contains(store.activePageIndex) else { return }
        if let idx = store.config.pages[store.activePageIndex].widgets.firstIndex(where: { $0.id == widget.id }) {
            store.config.pages[store.activePageIndex].widgets[idx] = widget
        }
    }

    private func deleteWidget(_ widget: DashboardWidget) {
        guard store.config.pages.indices.contains(store.activePageIndex) else { return }
        store.config.pages[store.activePageIndex].widgets.removeAll { $0.id == widget.id }
    }
}

private struct EditWidgetSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var widget: DashboardWidget
    var onSave: (DashboardWidget) -> Void
    var onDelete: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Sensor") {
                    Picker("Sensor", selection: $widget.sensorId) {
                        ForEach(store.allSensors) { s in
                            Text("\(s.name) (\(s.id))").tag(s.id)
                        }
                    }
                    TextField("Custom label (optional)", text: Binding(
                        get: { widget.customLabel ?? "" },
                        set: { widget.customLabel = $0.isEmpty ? nil : $0 }
                    ))
                }
                Section("Gauge Style") {
                    Picker("Style", selection: $widget.style) {
                        ForEach(WidgetStyle.allCases) { st in
                            Text(st.rawValue).tag(st)
                        }
                    }
                    Picker("Width", selection: $widget.span) {
                        Text("Half width (1 col)").tag(1)
                        Text("Full width (2 cols)").tag(2)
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
                    Button("Save") {
                        onSave(widget)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct AddWidgetSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSensorId: String = "01:0C"
    @State private var style: WidgetStyle = .arc
    @State private var span: Int = 1
    var onAdd: (DashboardWidget) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Pick Sensor") {
                    Picker("Sensor", selection: $selectedSensorId) {
                        ForEach(store.allSensors) { s in
                            Text("\(s.name) [\(s.id)]").tag(s.id)
                        }
                    }
                }
                Section("Appearance") {
                    Picker("Style", selection: $style) {
                        ForEach(WidgetStyle.allCases) { st in
                            Text(st.rawValue).tag(st)
                        }
                    }
                    Picker("Width", selection: $span) {
                        Text("Half width").tag(1)
                        Text("Full width").tag(2)
                    }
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
                TextField("Page title (e.g. Dyno)", text: $title)
                TextField("Subtitle (optional)", text: $subtitle)
            }
            .navigationTitle("Add dashboard page")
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

private struct LiveGraphSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIds: [String] = ["01:0C", "derived:boost", "01:11"]

    private let palette: [Color] = [.cyan, .red, .orange, .green]

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if selectedIds.isEmpty {
                    Text("Add sensors to plot them live.")
                        .foregroundStyle(.secondary)
                        .frame(maxHeight: .infinity)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.35))
                        GeometryReader { geo in
                            ForEach(Array(selectedIds.enumerated()), id: \.element) { idx, sid in
                                if let sensor = store.sensor(for: sid),
                                   let series = store.history[sid], series.count >= 2 {
                                    let r = sensor.displayRange(store.config.unitSystem)
                                    let span = max(0.0001, r.upperBound - r.lowerBound)
                                    Path { p in
                                        for (i, raw) in series.enumerated() {
                                            let dv = sensor.displayValue(raw, unitSystem: store.config.unitSystem)
                                            let x = geo.size.width * CGFloat(i) / CGFloat(series.count - 1)
                                            let norm = min(1, max(0, (dv - r.lowerBound) / span))
                                            let y = geo.size.height * (1 - CGFloat(norm))
                                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                                        }
                                    }
                                    .stroke(palette[idx % palette.count], lineWidth: 2.2)
                                }
                            }
                        }
                        .padding(12)
                    }
                    .frame(height: 240)
                    .padding(.horizontal)
                }

                List {
                    Section("Plotted Sensors (tap to toggle)") {
                        ForEach(store.allSensors) { s in
                            let isSelected = selectedIds.contains(s.id)
                            Button {
                                if isSelected {
                                    selectedIds.removeAll { $0 == s.id }
                                } else if selectedIds.count < 4 {
                                    selectedIds.append(s.id)
                                }
                            } label: {
                                HStack {
                                    if let pos = selectedIds.firstIndex(of: s.id) {
                                        Circle().fill(palette[pos % palette.count]).frame(width: 10, height: 10)
                                    }
                                    Text(s.name)
                                    Spacer()
                                    Text(s.formatValue(store.values[s.id], unitSystem: store.config.unitSystem))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Live Graph")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
