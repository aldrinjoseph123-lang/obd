import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var metricKitObserver: MetricKitObserver
    let palette: DCFPalette

    @State private var backupMessage: String?
    @State private var showRestorePagesConfirm = false
    @State private var showResetAllConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection and lifecycle") {
                    Button {
                        session.isShowingConnectionSheet = true
                    } label: {
                        LabeledContent("OBD adapter", value: session.lifecycleState.shortLabel)
                    }
                    Toggle("Adaptive timing (ATAT1)", isOn: $session.config.adaptiveTiming)
                    Toggle("Single-PID polling", isOn: $session.config.singlePidAdapters)
                    Text(AccessorySetupAvailability.statusSummary)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }

                Section("Storage and retention") {
                    LabeledContent("Stored trips", value: "\(tripRepository.trips.count)")
                    LabeledContent("Storage used", value: ByteCountFormatter.string(fromByteCount: tripRepository.totalStorageBytes, countStyle: .file))
                    Stepper("Retain up to \(session.config.maxStoredTrips) trips", value: $session.config.maxStoredTrips, in: 5...100, step: 5)
                    Text("The latest completed trip is protected from automatic cleanup. Recordings use CompleteUntilFirstUserAuthentication protection.")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }

                Section("Appearance and shift light") {
                    Picker("Mode", selection: $session.config.theme.appearanceMode) {
                        ForEach(DCFAppearanceMode.allCases) { m in Text(m.rawValue).tag(m) }
                    }
                    Toggle("Shift light bar", isOn: $session.config.theme.shiftLight)
                    Toggle("Flash at shift point", isOn: $session.config.theme.shiftFlash)
                    HStack {
                        Text("Shift rpm")
                        Spacer()
                        Text("\(Int(session.config.theme.shiftRpm)) rpm")
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
                    }
                    Slider(value: $session.config.theme.shiftRpm, in: 4500...7200, step: 100)
                    Toggle("Smooth gauge interpolation", isOn: $session.config.theme.smoothGauges)
                    Toggle("Keep screen awake while connected", isOn: $session.config.theme.keepScreenOn)
                }

                Section("Units") {
                    Picker("Unit system", selection: $session.config.unitSystem) {
                        ForEach(UnitSystem.allCases) { u in Text(u.rawValue).tag(u) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Application diagnostics") {
                    Text(metricKitObserver.lastDiagnosticSummary)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }

                Section("Backup and reset") {
                    Button("Copy config backup") {
                        UIPasteboard.general.string = session.exportBackupJSON()
                        backupMessage = "Configuration copied to clipboard."
                    }
                    Button("Restore config backup") {
                        if let txt = UIPasteboard.general.string, session.importBackupJSON(txt) {
                            backupMessage = "Configuration restored."
                        } else {
                            backupMessage = "Clipboard does not contain valid configuration JSON. Copy a backup first, then try again."
                        }
                    }
                    if let backupMessage {
                        Text(backupMessage)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.info)
                    }
                    Button("Restore default pages") { showRestorePagesConfirm = true }
                    Button("Reset all settings", role: .destructive) { showResetAllConfirm = true }
                }

                Section("Attributions") {
                    Text("3D car model: 2024 Hyundai Elantra N by Ddiaz Design (sketchfab.com/ddiaz-design), CC BY-NC-SA 4.0.")
                        .font(DCFTypography.label).foregroundStyle(palette.ink2)
                    Text("Hyundai Mode 22 PIDs adapted from OBDb (CC-BY-SA-4.0). Font: Urbanist (SIL OFL 1.1).")
                        .font(DCFTypography.label).foregroundStyle(palette.ink2)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Settings")
            .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
                Button("Restore pages") { session.restoreDefaultPages() }
            }
            .confirmationDialog("Reset all settings and dashboards to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
                Button("Reset settings", role: .destructive) { session.restoreAllDefaults() }
            }
        }
    }
}
