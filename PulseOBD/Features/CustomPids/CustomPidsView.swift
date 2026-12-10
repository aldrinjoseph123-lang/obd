import SwiftUI

struct CustomPidsView: View {
    @EnvironmentObject private var session: SessionManager
    let palette: DCFPalette

    @State private var showNewPid = false
    @State private var editingPid: OBDSensor?
    @State private var exportedJSON: String?
    @State private var showImportAlert = false
    @State private var importText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Add any manufacturer-specific value your car's modules expose (e.g. Hyundai mode 22 PIDs from community lists). Each custom PID becomes a normal sensor you can put on dashboards, graphs, logs and alerts.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)

                Button {
                    AldrinHaptics.tap()
                    showNewPid = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                        Text("New PID")
                    }
                    .font(DCFTypography.buttonLabel)
                    .foregroundStyle(palette.onAction)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.action))
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    ShareLink(item: session.exportBackupJSON()) {
                        Text("Export")
                            .font(DCFTypography.urbanist(15, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                            .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                    }

                    Button {
                        AldrinHaptics.tap()
                        showImportAlert = true
                    } label: {
                        Text("Import")
                            .font(DCFTypography.urbanist(15, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                            .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }

                Text("ELANTRA N PACK")
                    .font(DCFTypography.urbanist(11, weight: .medium))
                    .tracking(1.4)
                    .foregroundStyle(palette.ink3)
                    .padding(.top, 4)

                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Oil temperature, turbo boost, wastegate position, knock retard and DCT temperatures — Hyundai-specific values decoded by the OBDb community project (CC-BY-SA-4.0). Tap a PID and use \"Test now\" with the engine running to confirm it.")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)

                        Button {
                            AldrinHaptics.tap()
                            session.restoreElantraNPackDefaults()
                        } label: {
                            Text("Restore pack defaults")
                                .font(DCFTypography.urbanist(14, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .padding(.horizontal, 18)
                                .frame(height: 42)
                                .background(Capsule().fill(palette.surface2))
                                .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("YOUR CUSTOM PIDS")
                    .font(DCFTypography.urbanist(11, weight: .medium))
                    .tracking(1.4)
                    .foregroundStyle(palette.ink3)
                    .padding(.top, 4)

                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(session.config.customPids.enumerated()), id: \.element.id) { idx, pid in
                            Button {
                                AldrinHaptics.tap()
                                editingPid = pid
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(pid.name)
                                            .font(DCFTypography.urbanist(15, weight: .regular))
                                            .foregroundStyle(palette.ink)
                                        Text("\(pid.header) · \(pid.command) · \(pid.formula)")
                                            .font(DCFTypography.urbanist(12, weight: .regular))
                                            .foregroundStyle(palette.ink3)
                                        if !pid.notes.isEmpty {
                                            Text(pid.notes)
                                                .font(DCFTypography.urbanist(11.5, weight: .regular))
                                                .foregroundStyle(palette.ink3)
                                                .lineLimit(2)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.ink3)
                                }
                                .padding(16)
                            }
                            .buttonStyle(.plain)

                            if idx < session.config.customPids.count - 1 {
                                Rectangle().fill(palette.line).frame(height: 1).padding(.horizontal, 16)
                            }
                        }
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showNewPid) {
            CustomPidFormModal(existing: nil, palette: palette) { created in
                session.config.customPids.append(created)
            }
            .environmentObject(session)
        }
        .sheet(item: $editingPid) { pid in
            CustomPidFormModal(existing: pid, palette: palette) { updated in
                if let idx = session.config.customPids.firstIndex(where: { $0.id == updated.id }) {
                    session.config.customPids[idx] = updated
                }
            }
            .environmentObject(session)
        }
        .alert("Import configuration JSON", isPresented: $showImportAlert) {
            TextField("Paste exported JSON", text: $importText)
            Button("Cancel", role: .cancel) { importText = "" }
            Button("Import") {
                _ = session.importBackupJSON(importText)
                importText = ""
            }
        }
    }
}

private struct CustomPidFormModal: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss

    let existing: OBDSensor?
    let palette: DCFPalette
    let onSave: (OBDSensor) -> Void

    @State private var name: String
    @State private var shortLabel: String
    @State private var header: String
    @State private var command: String
    @State private var formula: String
    @State private var unit: String
    @State private var category: SensorCategory
    @State private var minStr: String
    @State private var maxStr: String
    @State private var decimals: Double
    @State private var fastPolling = true
    @State private var testStatus: String?

    init(existing: OBDSensor?, palette: DCFPalette, onSave: @escaping (OBDSensor) -> Void) {
        self.existing = existing
        self.palette = palette
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _shortLabel = State(initialValue: existing?.shortLabel ?? "")
        _header = State(initialValue: existing?.header ?? "7E0")
        _command = State(initialValue: existing?.command ?? "220101")
        _formula = State(initialValue: existing?.formula ?? "A")
        _unit = State(initialValue: existing?.unit ?? "")
        _category = State(initialValue: existing?.category ?? .custom)
        _minStr = State(initialValue: String(format: "%.0f", existing?.minValue ?? 0))
        _maxStr = State(initialValue: String(format: "%.0f", existing?.maxValue ?? 100))
        _decimals = State(initialValue: Double(existing?.decimals ?? 1))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(existing == nil ? "New custom PID" : "Edit custom PID")
                    .font(DCFTypography.urbanist(22, weight: .regular))
                    .foregroundStyle(palette.ink)
                    .padding(.top, 8)

                field("Name", text: $name, placeholder: "Sensor name")
                field("Short label", text: $shortLabel, placeholder: "Tile label")

                HStack(spacing: 10) {
                    field("Header", text: $header, placeholder: "7E0")
                    field("Command", text: $command, placeholder: "220101")
                }

                field("Formula", text: $formula, placeholder: "A")

                HStack(spacing: 10) {
                    field("Unit", text: $unit, placeholder: "°C / kPa")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Category")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Picker("Category", selection: $category) {
                            ForEach(SensorCategory.allCases) { c in
                                Text(c.rawValue).tag(c)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))
                    }
                }

                HStack(spacing: 10) {
                    field("Min", text: $minStr, placeholder: "0")
                    field("Max", text: $maxStr, placeholder: "100")
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Decimals")
                        Spacer()
                        Text("\(Int(decimals.rounded()))")
                    }
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                    Slider(value: $decimals, in: 0...3, step: 1)
                        .tint(palette.action)
                }

                Toggle(isOn: $fastPolling) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fast polling")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink)
                        Text("Poll every cycle instead of every few cycles")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }
                }
                .tint(palette.action)

                Button {
                    AldrinHaptics.tap()
                    let probe = buildSensor()
                    Task {
                        testStatus = await session.testCustomPid(probe)
                    }
                } label: {
                    Text(testStatus ?? "Test now")
                        .font(DCFTypography.urbanist(14, weight: .medium))
                        .foregroundStyle(palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(palette.surface2))
                        .overlay(Capsule().stroke(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)

                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                        .padding(.trailing, 14)

                    Button {
                        onSave(buildSensor())
                        dismiss()
                    } label: {
                        Text("Save")
                            .font(DCFTypography.buttonLabel)
                            .foregroundStyle(palette.onAction)
                            .padding(.horizontal, 22)
                            .frame(height: 44)
                            .background(Capsule().fill(palette.action))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .background(palette.surface.ignoresSafeArea())
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink2)
            TextField(placeholder, text: text)
                .font(DCFTypography.body)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))
        }
    }

    private func buildSensor() -> OBDSensor {
        let lo = Double(minStr) ?? 0
        let hi = Double(maxStr) ?? 100
        return OBDSensor(
            id: existing?.id ?? "C:\(UUID().uuidString.prefix(8))",
            name: name.isEmpty ? "Custom sensor" : name,
            shortLabel: shortLabel.isEmpty ? (name.isEmpty ? "Custom" : String(name.prefix(12))) : shortLabel,
            command: command.uppercased(),
            header: header.uppercased(),
            formula: formula.isEmpty ? "A" : formula,
            unit: unit,
            unitKind: existing?.unitKind ?? .none,
            category: category,
            minValue: min(lo, hi),
            maxValue: max(lo + 1, hi),
            cautionHigh: existing?.cautionHigh,
            criticalHigh: existing?.criticalHigh,
            cautionLow: existing?.cautionLow,
            criticalLow: existing?.criticalLow,
            decimals: Int(decimals.rounded()),
            isCustom: true,
            isElantraNPack: existing?.isElantraNPack ?? false,
            notes: existing?.notes ?? ""
        )
    }
}
