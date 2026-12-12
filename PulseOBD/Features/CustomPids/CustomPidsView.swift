import SwiftUI
import UIKit

private struct ExportedFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct CustomPidsView: View {
    @EnvironmentObject private var session: SessionManager
    let palette: DCFPalette

    @State private var showNewPid = false
    @State private var editingPid: OBDSensor?
    @State private var showImportAlert = false
    @State private var importText = ""
    @State private var statusBanner: String?
    @State private var exportItem: ExportedFileItem?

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
                    Button {
                        AldrinHaptics.tap()
                        exportConfiguration()
                    } label: {
                        Text("Export")
                            .font(DCFTypography.urbanist(15, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                            .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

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
                            withAnimation {
                                statusBanner = "Elantra N PID pack restored to defaults."
                            }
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

                if let statusBanner {
                    PulseGlassCard(palette: palette, cornerRadius: 14, padding: 12) {
                        HStack {
                            Text(statusBanner)
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Button("Dismiss") { self.statusBanner = nil }
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }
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
            CustomPidFormModal(existing: nil, palette: palette, onSave: { created in
                session.config.customPids.append(created)
            }, onDelete: nil)
            .environmentObject(session)
        }
        .sheet(item: $editingPid) { pid in
            CustomPidFormModal(existing: pid, palette: palette, onSave: { updated in
                if let idx = session.config.customPids.firstIndex(where: { $0.id == updated.id }) {
                    session.config.customPids[idx] = updated
                }
            }, onDelete: {
                session.deleteCustomPid(id: pid.id)
            })
            .environmentObject(session)
        }
        .sheet(item: $exportItem) { item in
            ActivityShareSheet(items: [item.url])
        }
        .alert("Import configuration JSON", isPresented: $showImportAlert) {
            TextField("Paste exported JSON", text: $importText)
            Button("Cancel", role: .cancel) { importText = "" }
            Button("Import") {
                let ok = session.importBackupJSON(importText)
                withAnimation {
                    statusBanner = ok ? "Configuration imported successfully." : "Invalid JSON — import failed."
                }
                importText = ""
            }
        }
    }

    private func exportConfiguration() {
        let json = session.exportBackupJSON()
        UIPasteboard.general.string = json
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBD-config.json")
        do {
            try json.write(to: url, atomically: true, encoding: .utf8)
            exportItem = ExportedFileItem(url: url)
            withAnimation {
                statusBanner = "Copied configuration JSON and opened export sheet."
            }
        } catch {
            withAnimation {
                statusBanner = "Copied configuration JSON to clipboard."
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
    let onDelete: (() -> Void)?

    @State private var name: String
    @State private var shortLabel: String
    @State private var header: String
    @State private var command: String
    @State private var formula: String
    @State private var unit: String
    @State private var unitKind: UnitKind
    @State private var category: SensorCategory
    @State private var minStr: String
    @State private var maxStr: String
    @State private var decimals: Double
    @State private var fastPolling = true
    @State private var testStatus: String?

    init(existing: OBDSensor?, palette: DCFPalette, onSave: @escaping (OBDSensor) -> Void, onDelete: (() -> Void)?) {
        self.existing = existing
        self.palette = palette
        self.onSave = onSave
        self.onDelete = onDelete
        _name = State(initialValue: existing?.name ?? "")
        _shortLabel = State(initialValue: existing?.shortLabel ?? "")
        _header = State(initialValue: existing?.header ?? "7E0")
        _command = State(initialValue: existing?.command ?? "220101")
        _formula = State(initialValue: existing?.formula ?? "A")
        _unit = State(initialValue: existing?.unit ?? "")
        _unitKind = State(initialValue: existing?.unitKind ?? .none)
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
                        .pickerStyle(.menu)
                        .tint(palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Unit conversion")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                    Picker("Unit conversion", selection: $unitKind) {
                        Text("Fixed (as entered)").tag(UnitKind.none)
                        Text("Temperature (°C / °F)").tag(UnitKind.tempC)
                        Text("Boost (bar / psi / kPa)").tag(UnitKind.boostKpa)
                        Text("Pressure (kPa / bar / psi)").tag(UnitKind.pressureKpa)
                        Text("Speed (km/h / mph)").tag(UnitKind.speedKmh)
                        Text("RPM").tag(UnitKind.rpm)
                        Text("Percent (%)").tag(UnitKind.percent)
                        Text("Voltage (V)").tag(UnitKind.voltage)
                        Text("Angle (°)").tag(UnitKind.degrees)
                        Text("Torque (N·m / lb·ft)").tag(UnitKind.torqueNm)
                    }
                    .pickerStyle(.menu)
                    .tint(palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.line, lineWidth: 1))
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
                        .tint(palette.accent)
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
                .tint(palette.accent)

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
                    if let onDelete {
                        Button(role: .destructive) {
                            AldrinHaptics.tap()
                            onDelete()
                            dismiss()
                        } label: {
                            Text("Delete")
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.danger)
                        }
                    }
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
            unitKind: unitKind,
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
    private func exportConfiguration() {
        let json = session.exportBackupJSON()
        UIPasteboard.general.string = json
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PulseOBD-config.json")
        do {
            try json.write(to: url, atomically: true, encoding: .utf8)
            exportItem = ExportedFileItem(url: url)
            withAnimation {
                statusBanner = "Copied configuration JSON and opened export sheet."
            }
        } catch {
            withAnimation {
                statusBanner = "Copied configuration JSON to clipboard."
            }
        }
    }
}
