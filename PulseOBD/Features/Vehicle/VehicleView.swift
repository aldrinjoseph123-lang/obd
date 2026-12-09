import SwiftUI

struct VehicleView: View {
    enum CatalogTab: String, CaseIterable, Identifiable {
        case custom = "Elantra N"
        case standard = "Standard"
        case alerts = "Alerts"
        var id: String { rawValue }
    }

    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    let palette: DCFPalette

    @State private var searchText = ""
    @State private var activeTab: CatalogTab = .custom
    @State private var showBaselinePro = false
    @State private var showAddCustomPID = false
    @State private var editingCustomPID: OBDSensor?
    @State private var testResultById: [String: String] = [:]
    @State private var showAddAlert = false
    @State private var showClearDTCConfirm = false
    @State private var addedToastSensorId: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    HStack(alignment: .top) {
                        AldrinHeaderBand(
                            lightLead: "Car",
                            heavyFocus: "health",
                            contextDim: session.dtcs.isEmpty ? "Zero trouble codes," : "\(session.dtcs.count) trouble code(s),",
                            contextBright: session.baselineSummary.isCalibrated ? "baseline locked" : "baselining active",
                            palette: palette
                        )
                        Spacer()
                        DCFIconButton(systemName: "plus", accessibilityLabelText: "New custom sensor", palette: palette) {
                            AldrinHaptics.tap()
                            showAddCustomPID = true
                        }
                    }

                    NavigationLink {
                        Car3DView(publisher: publisher, palette: palette)
                            .environmentObject(session)
                    } label: {
                        AldrinVehicleStageCard(
                            vehicleName: session.config.vehicleProfile.name,
                            coolantTemp: formatSensor("01:05", fallbackUnit: "°C"),
                            oilTemp: formatSensor(publisher.snapshot.values["C:n_oil"] != nil ? "C:n_oil" : "01:5C", fallbackUnit: "°C"),
                            batteryVolts: formatSensor("01:42", fallbackUnit: "V"),
                            intakeTemp: formatSensor("01:0F", fallbackUnit: "°C"),
                            hasFault: !session.dtcs.isEmpty || !session.activeAnomalies.isEmpty,
                            isLive: session.lifecycleState.isLiveOrSimulated,
                            palette: palette
                        )
                    }
                    .buttonStyle(.plain)
                    .aldrinRise()

                    vehicleProfileAndBaselineTray

                    dtcPlate

                    catalogSection

                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.top, DCFSpacing.sm)
            }
            .background(palette.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAddCustomPID) {
                CustomPIDEditorSheet(existing: nil, palette: palette) { newPid in
                    session.config.customPids.append(newPid)
                }
                .environmentObject(session)
            }
            .sheet(item: $editingCustomPID) { pid in
                CustomPIDEditorSheet(existing: pid, palette: palette) { updated in
                    if let idx = session.config.customPids.firstIndex(where: { $0.id == updated.id }) {
                        session.config.customPids[idx] = updated
                    }
                }
                .environmentObject(session)
            }
            .sheet(isPresented: $showAddAlert) {
                AddAlertSheet(palette: palette) { rule in
                    session.config.alerts.append(rule)
                }
                .environmentObject(session)
            }
            .confirmationDialog("Clear all stored trouble codes (Mode 04)?", isPresented: $showClearDTCConfirm, titleVisibility: .visible) {
                Button("Clear codes", role: .destructive) {
                    AldrinHaptics.tap()
                    Task { await session.clearDTCs() }
                }
            }
        }
    }

    private func formatSensor(_ id: String, fallbackUnit: String) -> String {
        guard let val = publisher.snapshot.values[id] else { return "—" }
        if let s = session.sensor(for: id) {
            return "\(s.formatValue(val, unitSystem: session.config.unitSystem)) \(s.displayUnit(session.config.unitSystem))"
        }
        return "\(String(format: "%.0f", val)) \(fallbackUnit)"
    }

    // MARK: - Profile & Automated Baseline Tray

    private var vehicleProfileAndBaselineTray: some View {
        let summary = session.baselineSummary
        return AldrinTray(palette: palette) {
            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                    HStack {
                        Text("Powertrain and adapter")
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Spacer()
                        if let matrix = session.capabilityMatrix {
                            DiagnosticBadge(
                                title: String(format: "%.0f ms", matrix.adapter.measuredLatencyMs),
                                icon: "bolt.horizontal",
                                color: palette.signalMark,
                                foregroundColor: palette.ink
                            )
                        }
                    }

                    keyValueRow("Transmission", session.config.vehicleProfile.transmission)
                    keyValueRow("Protocol", session.capabilityMatrix?.vehicle.protocolDescription ?? session.config.vehicleProfile.canProtocolHint)
                    if let vin = session.capabilityMatrix?.vehicle.vin {
                        keyValueRow("VIN", vin)
                    }
                    if let matrix = session.capabilityMatrix {
                        keyValueRow("Tier", matrix.capabilityTierLabel)
                        if matrix.adapter.requiresManualUnplug {
                            Text("Unplug this adapter when parked for long periods to protect the 12 V battery.")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.warning)
                                .padding(.top, 2)
                        }
                    }
                }
            }

            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    Button {
                        AldrinHaptics.select()
                        withAnimation(DCFMotion.base(reduceMotion: reduceMotion)) {
                            showBaselinePro.toggle()
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Environmental baseline (Pro)")
                                    .font(DCFTypography.cardTitle)
                                    .foregroundStyle(palette.ink)
                                Text("\(summary.currentRegime.rawValue) · \(summary.climateZone.rawValue)")
                                    .font(DCFTypography.label)
                                    .foregroundStyle(palette.ink2)
                            }
                            Spacer()
                            Image(systemName: showBaselinePro ? "chevron.up" : "chevron.down")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(palette.ink2)
                                .frame(width: 32, height: 32)
                                .background(palette.glassFill, in: Circle())
                        }
                    }
                    .buttonStyle(.plain)

                    if let coolantStats = summary.regimeStats["\(summary.currentRegime.rawValue)|01:05"] {
                        let liveCoolant = publisher.snapshot.values["01:05"]
                        AldrinRangeRuler(
                            minDomain: 50,
                            maxDomain: 120,
                            rangeLow: coolantStats.p05,
                            rangeHigh: max(coolantStats.p05 + 1, coolantStats.p95),
                            currentValue: liveCoolant,
                            unit: "°C",
                            palette: palette,
                            isOutOfRange: (liveCoolant ?? 0) > (coolantStats.p95 + 6)
                        )
                    }

                    if showBaselinePro {
                        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                            keyValueRow("Fingerprint", summary.vehicleDescription.isEmpty ? session.config.vehicleProfile.name : summary.vehicleDescription)
                            keyValueRow("Calibration", summary.isCalibrated ? "Locked (\(summary.calibratedRegimeCount)/4 regimes)" : "Learning (\(summary.totalSamplesCollected) samples)")
                            keyValueRow("Adaptation", summary.isAdaptationFrozen ? (summary.freezeReason ?? "Frozen") : "Adapting on fault-free trips")
                            if let coolantStats = summary.regimeStats["\(summary.currentRegime.rawValue)|01:05"] {
                                keyValueRow("Coolant median", String(format: "%.1f °C (MAD %.1f)", coolantStats.median, coolantStats.mad))
                            }
                            if let voltStats = summary.regimeStats["\(summary.currentRegime.rawValue)|01:42"] {
                                keyValueRow("Alternator median", String(format: "%.2f V (MAD %.2f)", voltStats.median, voltStats.mad))
                            }
                        }
                        .padding(.top, DCFSpacing.xxs)
                    }
                }
            }
        }
    }

    // MARK: - Trouble Codes (DTC)

    private var dtcPlate: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                HStack {
                    Text("Trouble codes")
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)
                    Spacer()
                    if !session.dtcs.isEmpty {
                        DiagnosticBadge(
                            title: "\(session.dtcs.count) active",
                            icon: "exclamationmark.triangle",
                            color: palette.danger,
                            foregroundColor: palette.ink
                        )
                    }
                }

                if session.dtcs.isEmpty {
                    Text(session.lifecycleState.isLiveOrSimulated ? "Zero confirmed or pending Mode 03/07 codes." : "Connect an adapter or simulator to scan trouble codes.")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                } else {
                    ForEach(session.dtcs) { dtc in
                        HStack {
                            Circle()
                                .fill(dtc.isPending ? palette.warning : palette.danger)
                                .frame(width: 7, height: 7)
                            Text(dtc.code)
                                .font(DCFTypography.monoCaption)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Text(dtc.isPending ? "Pending" : "Confirmed")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }
                        .padding(.vertical, 4)
                    }
                }

                HStack(spacing: DCFSpacing.sm) {
                    Button(session.isScanningDTCs ? "Scanning" : "Scan codes") {
                        AldrinHaptics.tap()
                        Task { await session.scanDTCs() }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))
                    .disabled(!session.lifecycleState.isLiveOrSimulated || session.isScanningDTCs)

                    if !session.dtcs.isEmpty {
                        Button("Clear codes") {
                            showClearDTCConfirm = true
                        }
                        .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                        .disabled(!session.lifecycleState.isLiveOrSimulated)
                    }
                }
            }
        }
    }

    // MARK: - Sensors & Alert Catalog

    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            AldrinSegmentedPills(
                options: CatalogTab.allCases,
                selection: $activeTab,
                label: { $0.rawValue },
                palette: palette
            )

            if activeTab != .alerts {
                HStack(spacing: DCFSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(palette.ink2)
                    TextField("Search sensors or Mode 22 commands", text: $searchText)
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.ink3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DCFSpacing.md)
                .frame(minHeight: DCFSpacing.touchTargetMin)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))
            }

            switch activeTab {
            case .custom:
                AldrinTray(palette: palette) {
                    ForEach(filteredCustom) { pid in
                        customPIDPlate(pid)
                    }
                    AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                        HStack {
                            Text("Reset Elantra N PID pack")
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink2)
                            Spacer()
                            Button("Restore") {
                                AldrinHaptics.tap()
                                session.restoreElantraNPackDefaults()
                            }
                            .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                        }
                    }
                }

            case .standard:
                AldrinTray(palette: palette) {
                    ForEach(filteredStandard) { sensor in
                        standardSensorPlate(sensor)
                    }
                }

            case .alerts:
                AldrinTray(palette: palette) {
                    ForEach($session.config.alerts) { $rule in
                        AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                            Toggle(isOn: $rule.enabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.sensor(for: rule.sensorId)?.name ?? rule.sensorId)
                                        .font(DCFTypography.cardTitle)
                                        .foregroundStyle(palette.ink)
                                    Text(alertLimitText(rule))
                                        .font(DCFTypography.label)
                                        .foregroundStyle(palette.ink2)
                                }
                            }
                        }
                    }
                    AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                        Button("Add alert rule") {
                            AldrinHaptics.tap()
                            showAddAlert = true
                        }
                        .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))
                    }
                }
            }
        }
    }

    private func customPIDPlate(_ pid: OBDSensor) -> some View {
        AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
            VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pid.name)
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Text("\(pid.header) · \(pid.command) · \(pid.formula)")
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink2)
                    }
                    Spacer()
                    Text("\(pid.formatValue(publisher.snapshot.values[pid.id], unitSystem: session.config.unitSystem)) \(pid.displayUnit(session.config.unitSystem))")
                        .font(DCFTypography.rowNumeral)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                        .aldrinNumericTransition()
                }

                if let testMsg = testResultById[pid.id] {
                    Text(testMsg)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.signalMark)
                }

                HStack(spacing: DCFSpacing.xs) {
                    Button("Test") {
                        AldrinHaptics.tap()
                        Task {
                            testResultById[pid.id] = "Querying ECU"
                            testResultById[pid.id] = await session.testCustomPid(pid)
                        }
                    }
                    .padding(.horizontal, DCFSpacing.md)
                    .frame(minHeight: 36)
                    .background(palette.glassFill, in: Capsule())
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink)
                    .buttonStyle(.plain)

                    Button(addedToastSensorId == pid.id ? "Added" : "Pin to page") {
                        AldrinHaptics.tap()
                        addSensorToActivePage(pid)
                    }
                    .padding(.horizontal, DCFSpacing.md)
                    .frame(minHeight: 36)
                    .background(addedToastSensorId == pid.id ? palette.signalTint : palette.glassFill, in: Capsule())
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink)
                    .buttonStyle(.plain)

                    Spacer()

                    Button("Edit") {
                        AldrinHaptics.select()
                        editingCustomPID = pid
                    }
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
                    .frame(minWidth: DCFSpacing.touchTargetMin, minHeight: 36)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func standardSensorPlate(_ sensor: OBDSensor) -> some View {
        AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DCFSpacing.xs) {
                        if session.supportedStandardPIDs.contains(sensor.id) {
                            Circle()
                                .fill(palette.success)
                                .frame(width: 6, height: 6)
                        }
                        Text(sensor.name)
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink)
                    }
                    Text("\(sensor.id) · \(sensor.category.rawValue)")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }
                Spacer()
                Text("\(sensor.formatValue(publisher.snapshot.values[sensor.id], unitSystem: session.config.unitSystem)) \(sensor.displayUnit(session.config.unitSystem))")
                    .font(DCFTypography.rowNumeral)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
                DCFIconButton(
                    systemName: addedToastSensorId == sensor.id ? "checkmark" : "plus",
                    accessibilityLabelText: "Add \(sensor.name) to active dashboard page",
                    palette: palette,
                    usesActionFill: addedToastSensorId == sensor.id
                ) {
                    AldrinHaptics.tap()
                    addSensorToActivePage(sensor)
                }
            }
        }
    }

    private func keyValueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(DCFTypography.appBody)
                .foregroundStyle(palette.ink2)
            Spacer()
            Text(value)
                .font(DCFTypography.appBody)
                .monospacedDigit()
                .foregroundStyle(palette.ink)
                .multilineTextAlignment(.trailing)
        }
    }

    private func alertLimitText(_ rule: AlertRule) -> String {
        var parts: [String] = []
        if let hi = rule.limitHigh { parts.append(String(format: "High %.1f", hi)) }
        if let lo = rule.limitLow { parts.append(String(format: "Low %.1f", lo)) }
        return parts.isEmpty ? "Enabled" : parts.joined(separator: " · ")
    }

    private func addSensorToActivePage(_ sensor: OBDSensor) {
        guard session.config.pages.indices.contains(session.activePageIndex) else { return }
        session.config.pages[session.activePageIndex].widgets.append(
            DashboardWidget(sensorId: sensor.id, style: .arc, span: 1)
        )
        addedToastSensorId = sensor.id
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if addedToastSensorId == sensor.id {
                addedToastSensorId = nil
            }
        }
    }
}

private struct CustomPIDEditorSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    let existing: OBDSensor?
    let palette: DCFPalette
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
                        AldrinHaptics.tap()
                        let draft = buildSensor()
                        Task { testFeedback = await session.testCustomPid(draft) }
                    }
                    if let testFeedback {
                        Text(testFeedback).font(DCFTypography.label).foregroundStyle(palette.signalMark)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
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
                    Button("Save") { AldrinHaptics.tap(); onSave(buildSensor()); dismiss() }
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
    let palette: DCFPalette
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
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("New alert rule")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        AldrinHaptics.tap()
                        onAdd(AlertRule(sensorId: sensorId, enabled: true, limitHigh: Double(highText), limitLow: Double(lowText), vibrate: vibrate, sound: sound))
                        dismiss()
                    }
                }
            }
        }
    }
}
