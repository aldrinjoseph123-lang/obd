import SwiftUI

struct VehicleView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    let palette: DCFPalette

    @State private var searchText = ""
    @State private var showAddCustomPID = false
    @State private var editingCustomPID: OBDSensor?
    @State private var testResultById: [String: String] = [:]
    @State private var showAddAlert = false
    @State private var showClearDTCConfirm = false

    private var filteredStandard: [OBDSensor] {
        SensorCatalog.standardSensors.filter { matchesSearch($0) }
    }

    private var filteredCustom: [OBDSensor] {
        session.config.customPids.filter { matchesSearch($0) }
    }

    private func matchesSearch(_ s: OBDSensor) -> Bool {
        guard !searchText.isEmpty else { return true }
        return s.name.localizedCaseInsensitiveContains(searchText)
            || s.id.localizedCaseInsensitiveContains(searchText)
            || s.command.localizedCaseInsensitiveContains(searchText)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Vehicle profile") {
                    LabeledContent("Model", value: session.config.vehicleProfile.name)
                    LabeledContent("Transmission", value: session.config.vehicleProfile.transmission)
                    LabeledContent("Protocol", value: session.capabilityMatrix?.vehicle.protocolDescription ?? session.config.vehicleProfile.canProtocolHint)
                    if let vin = session.capabilityMatrix?.vehicle.vin {
                        LabeledContent("VIN", value: vin)
                    }
                    if let cal = session.capabilityMatrix?.vehicle.calibrationId {
                        LabeledContent("Calibration ID", value: cal)
                    }
                    if let matrix = session.capabilityMatrix {
                        LabeledContent("Capability tier", value: matrix.capabilityTierLabel)
                        LabeledContent("Measured latency", value: String(format: "%.0f ms", matrix.adapter.measuredLatencyMs))
                        if matrix.adapter.requiresManualUnplug {
                            Text("This adapter did not confirm low-power sleep. Unplug when parked for long periods.")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.warning)
                        }
                    }
                    NavigationLink {
                        Car3DView(publisher: publisher, palette: palette)
                            .environmentObject(session)
                    } label: {
                        Label("Interactive 3D Elantra N", systemImage: "car.side")
                    }

                    DisclosureGroup("Environmental baseline (Pro)") {
                        let summary = session.baselineSummary
                        LabeledContent("Fingerprint", value: summary.vehicleDescription.isEmpty ? session.config.vehicleProfile.name : summary.vehicleDescription)
                        LabeledContent("Operating regime", value: summary.currentRegime.rawValue)
                        LabeledContent("Climate context", value: summary.climateZone.rawValue)
                        LabeledContent(
                            "Calibration",
                            value: summary.isCalibrated
                                ? "Locked (\(summary.calibratedRegimeCount)/4 regimes)"
                                : "Learning (\(summary.totalSamplesCollected) samples)"
                        )
                        LabeledContent(
                            "Adaptation",
                            value: summary.isAdaptationFrozen ? (summary.freezeReason ?? "Frozen") : "Adapting cleanly"
                        )
                        if let coolantStats = summary.regimeStats["\(summary.currentRegime.rawValue)|01:05"] {
                            LabeledContent(
                                "Coolant baseline",
                                value: String(format: "%.1f °C (5–95%% %.0f–%.0f, MAD %.1f)", coolantStats.median, coolantStats.p05, coolantStats.p95, coolantStats.mad)
                            )
                        }
                        if let voltStats = summary.regimeStats["\(summary.currentRegime.rawValue)|01:42"] {
                            LabeledContent(
                                "Alternator baseline",
                                value: String(format: "%.2f V (MAD %.2f)", voltStats.median, voltStats.mad)
                            )
                        }
                    }
                }

                Section("Trouble codes (DTC)") {
                    HStack {
                        Button {
                            Task { await session.scanDTCs() }
                        } label: {
                            Label(session.isScanningDTCs ? "Scanning" : "Scan codes", systemImage: "stethoscope")
                        }
                        .disabled(!session.lifecycleState.isLiveOrSimulated || session.isScanningDTCs)

                        Spacer()

                        Button("Clear codes", role: .destructive) {
                            showClearDTCConfirm = true
                        }
                        .disabled(session.dtcs.isEmpty || !session.lifecycleState.isLiveOrSimulated)
                    }

                    if session.dtcs.isEmpty {
                        Text(session.lifecycleState.isLiveOrSimulated ? "No trouble codes detected." : "Connect an adapter or simulator to scan Mode 03 and 07 codes.")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink2)
                    } else {
                        ForEach(session.dtcs) { dtc in
                            HStack {
                                Text(dtc.code)
                                    .font(DCFTypography.monoCaption)
                                    .foregroundStyle(dtc.isPending ? palette.warning : palette.danger)
                                Spacer()
                                Text(dtc.isPending ? "Pending" : "Confirmed")
                                    .font(DCFTypography.label)
                                    .foregroundStyle(palette.ink2)
                            }
                        }
                    }
                }

                Section("Sensor alerts") {
                    ForEach($session.config.alerts) { $rule in
                        let name = session.sensor(for: rule.sensorId)?.name ?? rule.sensorId
                        Toggle(name, isOn: $rule.enabled)
                            .font(DCFTypography.body)
                    }
                    .onDelete { offsets in
                        session.config.alerts.remove(atOffsets: offsets)
                    }
                    Button("Add alert rule") {
                        showAddAlert = true
                    }
                }

                Section("Elantra N Mode 22 and custom sensors") {
                    ForEach(filteredCustom) { pid in
                        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pid.name)
                                        .font(DCFTypography.cardTitle)
                                        .foregroundStyle(palette.ink)
                                    Text("\(pid.header) · \(pid.command) · \(pid.formula)")
                                        .font(DCFTypography.monoCaption)
                                        .foregroundStyle(palette.ink2)
                                }
                                Spacer()
                                Text(pid.formatValue(publisher.snapshot.values[pid.id], unitSystem: session.config.unitSystem))
                                    .font(DCFTypography.cardTitle)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink)
                            }

                            if let testMsg = testResultById[pid.id] {
                                Text(testMsg)
                                    .font(DCFTypography.label)
                                    .foregroundStyle(palette.warning)
                            }

                            HStack(spacing: DCFSpacing.sm) {
                                Button("Test sensor") {
                                    Task {
                                        testResultById[pid.id] = "Querying ECU"
                                        testResultById[pid.id] = await session.testCustomPid(pid)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Add to page") {
                                    addSensorToActivePage(pid)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Spacer()

                                Button("Edit") { editingCustomPID = pid }
                                    .font(DCFTypography.body)
                            }
                        }
                        .padding(.vertical, DCFSpacing.xxs)
                    }

                    Button("Restore Elantra N defaults") {
                        session.restoreElantraNPackDefaults()
                    }
                }

                Section("Standard OBD-II sensors") {
                    ForEach(filteredStandard) { sensor in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: DCFSpacing.xs) {
                                    Text(sensor.name)
                                        .font(DCFTypography.body)
                                        .foregroundStyle(palette.ink)
                                    if session.supportedStandardPIDs.contains(sensor.id) {
                                        Image(systemName: "checkmark.seal")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.success)
                                    }
                                }
                                Text("\(sensor.id) · \(sensor.category.rawValue)")
                                    .font(DCFTypography.label)
                                    .foregroundStyle(palette.ink2)
                            }
                            Spacer()
                            Text("\(sensor.formatValue(publisher.snapshot.values[sensor.id], unitSystem: session.config.unitSystem)) \(sensor.displayUnit(session.config.unitSystem))")
                                .font(DCFTypography.body)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink)
                            Button {
                                addSensorToActivePage(sensor)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.system(size: 18))
                                    .frame(minWidth: DCFSpacing.touchTargetMin, minHeight: DCFSpacing.touchTargetMin)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add \(sensor.name) to active dashboard page")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .searchable(text: $searchText, prompt: "Search sensors or formulas")
            .navigationTitle("Vehicle")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddCustomPID = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New custom sensor")
                }
            }
            .sheet(isPresented: $showAddCustomPID) {
                CustomPIDEditorSheet(existing: nil) { newPid in
                    session.config.customPids.append(newPid)
                }
                .environmentObject(session)
            }
            .sheet(item: $editingCustomPID) { pid in
                CustomPIDEditorSheet(existing: pid) { updated in
                    if let idx = session.config.customPids.firstIndex(where: { $0.id == updated.id }) {
                        session.config.customPids[idx] = updated
                    }
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddAlert) {
                AddAlertSheet { rule in
                    session.config.alerts.append(rule)
                }
                .environmentObject(session)
            }
            .confirmationDialog("Clear all stored trouble codes (Mode 04)?", isPresented: $showClearDTCConfirm, titleVisibility: .visible) {
                Button("Clear codes", role: .destructive) {
                    Task { await session.clearDTCs() }
                }
            }
        }
    }

    private func addSensorToActivePage(_ sensor: OBDSensor) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        session.config.pages[session.activePageIndex].widgets.append(
            DashboardWidget(sensorId: sensor.id, style: .arc, span: 1)
        )
    }
}

private struct CustomPIDEditorSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    let existing: OBDSensor?
    var onSave: (OBDSensor) -> Void

    @State private var name = ""
    @State private var shortLabel = ""
    @State private var header = "7E0"
    @State private var command = "220101"
    @State private var formula = "(A*256+B)/10"
    @State private var unit = ""
    @State private var minValue = "0"
    @State private var maxValue = "100"
    @State private var decimals = 1
    @State private var testFeedback: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Sensor name", text: $name)
                    TextField("Short label", text: $shortLabel)
                    TextField("Unit", text: $unit)
                }
                Section("Request and formula") {
                    TextField("CAN header (for example 7E0)", text: $header)
                        .textInputAutocapitalization(.characters)
                    TextField("Hex command (for example 220101)", text: $command)
                        .textInputAutocapitalization(.characters)
                    TextField("Formula", text: $formula)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Range") {
                    HStack {
                        TextField("Minimum", text: $minValue).keyboardType(.decimalPad)
                        TextField("Maximum", text: $maxValue).keyboardType(.decimalPad)
                    }
                    Stepper("Decimals: \(decimals)", value: $decimals, in: 0...3)
                }
                Section {
                    Button("Test formula") {
                        let draft = buildSensor()
                        Task { testFeedback = await session.testCustomPid(draft) }
                    }
                    if let testFeedback {
                        Text(testFeedback).font(.caption)
                    }
                }
            }
            .navigationTitle(existing == nil ? "New custom sensor" : "Edit custom sensor")
            .onAppear {
                if let e = existing {
                    name = e.name; shortLabel = e.shortLabel; header = e.header
                    command = e.command; formula = e.formula; unit = e.unit
                    minValue = "\(e.minValue)"; maxValue = "\(e.maxValue)"; decimals = e.decimals
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { onSave(buildSensor()); dismiss() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func buildSensor() -> OBDSensor {
        OBDSensor(
            id: existing?.id ?? "C:custom_\(UUID().uuidString.prefix(6))",
            name: name.isEmpty ? "Custom sensor" : name,
            shortLabel: shortLabel.isEmpty ? String(name.prefix(10)) : shortLabel,
            command: command.replacingOccurrences(of: " ", with: "").uppercased(),
            header: header.replacingOccurrences(of: " ", with: "").uppercased(),
            formula: formula,
            unit: unit,
            unitKind: .none,
            category: .custom,
            minValue: Double(minValue) ?? 0,
            maxValue: Double(maxValue) ?? 100,
            decimals: decimals,
            isCustom: true,
            isElantraNPack: existing?.isElantraNPack ?? false,
            notes: existing?.notes ?? "Custom Mode 22 PID"
        )
    }
}

private struct AddAlertSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    @State private var sensorId = "01:05"
    @State private var highText = "112"
    @State private var lowText = ""
    @State private var vibrate = true
    @State private var sound = true
    var onAdd: (AlertRule) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sensor", selection: $sensorId) {
                    ForEach(session.allSensors) { s in Text(s.name).tag(s.id) }
                }
                TextField("High limit (metric base)", text: $highText).keyboardType(.decimalPad)
                TextField("Low limit (metric base)", text: $lowText).keyboardType(.decimalPad)
                Toggle("Haptic alert", isOn: $vibrate)
                Toggle("Audio tone", isOn: $sound)
            }
            .navigationTitle("New alert rule")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onAdd(AlertRule(sensorId: sensorId, enabled: true, limitHigh: Double(highText), limitLow: Double(lowText), vibrate: vibrate, sound: sound))
                        dismiss()
                    }
                }
            }
        }
    }
}
