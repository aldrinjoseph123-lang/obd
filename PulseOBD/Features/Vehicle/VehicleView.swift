import SwiftUI

struct VehicleView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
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
                Section("Vehicle Profile") {
                    LabeledContent("Model", value: session.config.vehicleProfile.name)
                    LabeledContent("Transmission", value: session.config.vehicleProfile.transmission)
                    LabeledContent("Protocol", value: session.config.vehicleProfile.canProtocolHint)
                    NavigationLink {
                        Car3DView(publisher: publisher)
                            .environmentObject(session)
                    } label: {
                        Label("Interactive 3D Elantra N", systemImage: "car.side.fill")
                    }
                }

                Section("Diagnostics (DTC)") {
                    HStack {
                        Button {
                            Task { await session.scanDTCs() }
                        } label: {
                            Label(session.isScanningDTCs ? "Scanning…" : "Scan Fault Codes", systemImage: "stethoscope")
                        }
                        .disabled(!session.lifecycleState.isLiveOrSimulated || session.isScanningDTCs)

                        Spacer()

                        Button("Clear", role: .destructive) {
                            showClearDTCConfirm = true
                        }
                        .disabled(session.dtcs.isEmpty || !session.lifecycleState.isLiveOrSimulated)
                    }

                    if session.dtcs.isEmpty {
                        Text(session.lifecycleState.isLiveOrSimulated ? "No trouble codes detected." : "Connect to scan Mode 03 / 07 codes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(session.dtcs) { dtc in
                            HStack {
                                Text(dtc.code)
                                    .font(.system(.headline, design: .monospaced))
                                    .foregroundStyle(dtc.isPending ? .orange : .red)
                                Spacer()
                                Text(dtc.isPending ? "Pending" : "Confirmed")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    ForEach($session.config.alerts) { $rule in
                        let name = session.sensor(for: rule.sensorId)?.name ?? rule.sensorId
                        Toggle(name, isOn: $rule.enabled)
                    }
                    .onDelete { offsets in
                        session.config.alerts.remove(atOffsets: offsets)
                    }
                    Button("Add Alert Rule") {
                        showAddAlert = true
                    }
                } header: {
                    Text("Sensor Alerts")
                }

                Section {
                    ForEach(filteredCustom) { pid in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pid.name)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(pid.header) · \(pid.command) · \(pid.formula)")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(pid.formatValue(publisher.snapshot.values[pid.id], unitSystem: session.config.unitSystem))
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                            }

                            if let testMsg = testResultById[pid.id] {
                                Text(testMsg)
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }

                            HStack(spacing: 12) {
                                Button("Test") {
                                    Task {
                                        testResultById[pid.id] = "Asking ECU…"
                                        testResultById[pid.id] = await session.testCustomPid(pid)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Add to Page") {
                                    addSensorToActivePage(pid)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Spacer()

                                Button("Edit") { editingCustomPID = pid }
                                    .font(.caption)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Button("Restore Elantra N Pack Defaults") {
                        session.restoreElantraNPackDefaults()
                    }
                } header: {
                    Text("Elantra N Mode 22 & Custom PIDs")
                }

                Section("Standard OBD-II Sensors") {
                    ForEach(filteredStandard) { sensor in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(sensor.name)
                                        .font(.subheadline.weight(.medium))
                                    if session.supportedStandardPIDs.contains(sensor.id) {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Text("\(sensor.id) · \(sensor.category.rawValue)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(sensor.formatValue(publisher.snapshot.values[sensor.id], unitSystem: session.config.unitSystem)) \(sensor.displayUnit(session.config.unitSystem))")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Button {
                                addSensorToActivePage(sensor)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search PIDs or formulas")
            .navigationTitle("Vehicle")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddCustomPID = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("New Custom PID")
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
                Button("Clear DTCs", role: .destructive) {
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
                    TextField("Name", text: $name)
                    TextField("Short label", text: $shortLabel)
                    TextField("Unit", text: $unit)
                }
                Section("Request & Formula") {
                    TextField("CAN Header (e.g. 7E0)", text: $header)
                        .textInputAutocapitalization(.characters)
                    TextField("Command (e.g. 220101)", text: $command)
                        .textInputAutocapitalization(.characters)
                    TextField("Formula", text: $formula)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Range") {
                    HStack {
                        TextField("Min", text: $minValue).keyboardType(.decimalPad)
                        TextField("Max", text: $maxValue).keyboardType(.decimalPad)
                    }
                    Stepper("Decimals: \(decimals)", value: $decimals, in: 0...3)
                }
                Section {
                    Button("Test Formula / Live ECU") {
                        let draft = buildSensor()
                        Task { testFeedback = await session.testCustomPid(draft) }
                    }
                    if let testFeedback {
                        Text(testFeedback).font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Custom PID" : "Edit Custom PID")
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
            name: name.isEmpty ? "Custom PID" : name,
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
                Toggle("Haptic", isOn: $vibrate)
                Toggle("Sound", isOn: $sound)
            }
            .navigationTitle("New Alert")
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
