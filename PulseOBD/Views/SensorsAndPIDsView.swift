import SwiftUI

struct SensorsAndPIDsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var searchText = ""
    @State private var showAddCustomPID = false
    @State private var editingCustomPID: OBDSensor?
    @State private var testResultById: [String: String] = [:]

    private var theme: DriveTheme { store.config.theme.driveTheme }

    private var filteredStandard: [OBDSensor] {
        SensorCatalog.standardSensors.filter { matchesSearch($0) }
    }

    private var filteredCustom: [OBDSensor] {
        store.config.customPids.filter { matchesSearch($0) }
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
                Section {
                    Text("Oil temperature, turbo boost, wastegate, knock retard, DCT temperatures and gear — Hyundai Mode 22 PIDs from community OBDb lists (CC-BY-SA-4.0). Tap Test now with the engine running to verify.")
                        .font(.urbanist(12, weight: .medium))
                        .foregroundStyle(.secondary)

                    ForEach(filteredCustom) { pid in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pid.name)
                                        .font(.urbanist(15, weight: .bold))
                                    Text("\(pid.header) · \(pid.command) · \(pid.formula)")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(pid.formatValue(store.values[pid.id], unitSystem: store.config.unitSystem))
                                    .font(.urbanist(16, weight: .bold))
                                    .foregroundStyle(theme.primaryAccent)
                            }

                            if let testMsg = testResultById[pid.id] {
                                Text(testMsg)
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }

                            HStack(spacing: 12) {
                                Button("Test now") {
                                    Task {
                                        testResultById[pid.id] = "Asking the car…"
                                        testResultById[pid.id] = await store.testCustomPid(pid)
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

                                Button("Edit") {
                                    editingCustomPID = pid
                                }
                                .font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        let idsToDelete = offsets.map { filteredCustom[$0].id }
                        store.config.customPids.removeAll { idsToDelete.contains($0.id) }
                    }

                    Button("Restore pack defaults") {
                        store.restoreElantraNPackDefaults()
                    }
                    .foregroundStyle(theme.primaryAccent)
                } header: {
                    Text("Elantra N Pack & Custom Mode 22 PIDs")
                }

                Section {
                    ForEach(filteredStandard) { sensor in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(sensor.name)
                                        .font(.urbanist(14, weight: .semibold))
                                    if store.supportedStandardPIDs.contains(sensor.id) {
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
                            Text("\(sensor.formatValue(store.values[sensor.id], unitSystem: store.config.unitSystem)) \(sensor.displayUnit(store.config.unitSystem))")
                                .font(.urbanist(14, weight: .bold))
                                .monospacedDigit()
                            Button {
                                addSensorToActivePage(sensor)
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(theme.primaryAccent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Standard OBD-II (CARB) Sensors")
                }
            }
            .searchable(text: $searchText, prompt: "Search PIDs, commands or formulas")
            .navigationTitle("Sensors & PIDs")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddCustomPID = true
                    } label: {
                        Label("New PID", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddCustomPID) {
                CustomPIDEditorSheet(existing: nil) { newPid in
                    store.config.customPids.append(newPid)
                }
                .environmentObject(store)
            }
            .sheet(item: $editingCustomPID) { pid in
                CustomPIDEditorSheet(existing: pid) { updated in
                    if let idx = store.config.customPids.firstIndex(where: { $0.id == updated.id }) {
                        store.config.customPids[idx] = updated
                    }
                }
                .environmentObject(store)
            }
        }
    }

    private func addSensorToActivePage(_ sensor: OBDSensor) {
        guard store.config.pages.indices.contains(store.activePageIndex) else { return }
        store.config.pages[store.activePageIndex].widgets.append(
            DashboardWidget(sensorId: sensor.id, style: .arc, span: 1)
        )
    }
}

private struct CustomPIDEditorSheet: View {
    @EnvironmentObject private var store: AppStore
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
                    TextField("Name (e.g. Transmission temp)", text: $name)
                    TextField("Short gauge label", text: $shortLabel)
                    TextField("Unit (e.g. °C, psi, %)", text: $unit)
                }
                Section("OBD-II Request") {
                    TextField("CAN Header (e.g. 7E0, 7E1, 7E4)", text: $header)
                        .textInputAutocapitalization(.characters)
                    TextField("Command hex (e.g. 220101)", text: $command)
                        .textInputAutocapitalization(.characters)
                    TextField("Formula (e.g. (A*256+B)/10)", text: $formula)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Formula Reference") {
                    Text("A..Z = bytes 1–26, AA..AZ = 27–52, BA..BZ = 53–78.\nFunctions: signed(A), signed16(A*256+B), bit(A,3), min, max, abs, round, floor, ceil, sqrt, if(c,a,b)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Gauge Range") {
                    HStack {
                        TextField("Min", text: $minValue).keyboardType(.decimalPad)
                        TextField("Max", text: $maxValue).keyboardType(.decimalPad)
                    }
                    Stepper("Decimals: \(decimals)", value: $decimals, in: 0...3)
                }
                Section {
                    Button("Test formula / live ECU") {
                        let draft = buildSensor()
                        Task {
                            testFeedback = await store.testCustomPid(draft)
                        }
                    }
                    if let testFeedback {
                        Text(testFeedback).font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Add Custom PID" : "Edit Custom PID")
            .onAppear {
                if let e = existing {
                    name = e.name
                    shortLabel = e.shortLabel
                    header = e.header
                    command = e.command
                    formula = e.formula
                    unit = e.unit
                    minValue = "\(e.minValue)"
                    maxValue = "\(e.maxValue)"
                    decimals = e.decimals
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onSave(buildSensor())
                        dismiss()
                    }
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
            notes: existing?.notes ?? "User-defined Mode 22 PID"
        )
    }
}
