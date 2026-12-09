import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var backupMessage: String?
    @State private var showRestorePagesConfirm = false
    @State private var showResetAllConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    Button {
                        store.isShowingConnectionSheet = true
                    } label: {
                        HStack {
                            Label("OBD Adapter", systemImage: "antenna.radiowaves.left.and.right")
                            Spacer()
                            Text(store.ble.connectionState.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Adaptive timing (ATAT1)", isOn: $store.config.adaptiveTiming)
                    Toggle("Single-PID requests (slower, high compatibility)", isOn: $store.config.singlePidAdapters)
                }

                Section("Theme & Shift Light") {
                    Picker("Drive Theme", selection: $store.config.theme.driveTheme) {
                        ForEach(DriveTheme.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    Toggle("N branding & livery", isOn: $store.config.theme.nBranding)
                    Toggle("LED shift light bar", isOn: $store.config.theme.shiftLight)
                    Toggle("Flash at shift point", isOn: $store.config.theme.shiftFlash)
                    HStack {
                        Text("Shift RPM")
                        Spacer()
                        Text("\(Int(store.config.theme.shiftRpm)) rpm")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $store.config.theme.shiftRpm, in: 4500...7200, step: 100)
                    Toggle("Smooth gauge interpolation", isOn: $store.config.theme.smoothGauges)
                    Toggle("Keep screen awake while driving", isOn: $store.config.theme.keepScreenOn)
                }

                Section("Units") {
                    Picker("Unit System", selection: $store.config.unitSystem) {
                        ForEach(UnitSystem.allCases) { u in
                            Text(u.rawValue).tag(u)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Backup & Reset") {
                    Button("Copy config backup to clipboard (JSON)") {
                        UIPasteboard.general.string = store.exportBackupJSON()
                        backupMessage = "Copied dashboards, custom PIDs, alerts and settings to clipboard."
                    }
                    Button("Restore config from clipboard") {
                        if let txt = UIPasteboard.general.string, store.importBackupJSON(txt) {
                            backupMessage = "Backup restored."
                        } else {
                            backupMessage = "Clipboard doesn't contain a valid PulseOBD backup."
                        }
                    }
                    if let backupMessage {
                        Text(backupMessage)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Button("Restore default dashboard pages") {
                        showRestorePagesConfirm = true
                    }
                    Button("Reset all settings to defaults", role: .destructive) {
                        showResetAllConfirm = true
                    }
                }

                Section("Attributions") {
                    Text("3D car model: “2024 Hyundai Elantra N” by Ddiaz Design (sketchfab.com/ddiaz-design), CC BY-NC-SA 4.0.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Hyundai Mode 22 PIDs adapted from the OBDb community project (CC-BY-SA-4.0). Font: Urbanist (SIL OFL 1.1).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
                Button("Restore pages") { store.restoreDefaultPages() }
            }
            .confirmationDialog("Reset dashboards, custom PIDs, alerts and settings to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
                Button("Reset everything", role: .destructive) { store.restoreAllDefaults() }
            }
        }
    }
}
