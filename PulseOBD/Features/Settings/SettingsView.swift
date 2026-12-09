import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var metricKitObserver: MetricKitObserver
    @State private var backupMessage: String?
    @State private var showRestorePagesConfirm = false
    @State private var showResetAllConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection & iOS Lifecycle") {
                    Button {
                        session.isShowingConnectionSheet = true
                    } label: {
                        LabeledContent("OBD Adapter", value: session.lifecycleState.shortLabel)
                    }
                    Toggle("Adaptive timing (ATAT1)", isOn: $session.config.adaptiveTiming)
                    Toggle("Single-PID polling (high compatibility)", isOn: $session.config.singlePidAdapters)
                    Text(AccessorySetupAvailability.statusSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Recording & Storage Retention") {
                    LabeledContent("Stored Trips", value: "\(tripRepository.trips.count)")
                    LabeledContent("Storage Used", value: ByteCountFormatter.string(fromByteCount: tripRepository.totalStorageBytes, countStyle: .file))
                    Stepper("Keep up to \(session.config.maxStoredTrips) trips", value: $session.config.maxStoredTrips, in: 5...100, step: 5)
                    Text("The latest completed trip is always protected from automatic cleanup. Recordings use CompleteUntilFirstUserAuthentication protection.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Appearance & Shift Light") {
                    Picker("Theme", selection: $session.config.theme.driveTheme) {
                        ForEach(DriveTheme.allCases) { t in Text(t.rawValue).tag(t) }
                    }
                    Toggle("N branding", isOn: $session.config.theme.nBranding)
                    Toggle("LED shift light bar", isOn: $session.config.theme.shiftLight)
                    Toggle("Flash at shift point", isOn: $session.config.theme.shiftFlash)
                    HStack {
                        Text("Shift RPM")
                        Spacer()
                        Text("\(Int(session.config.theme.shiftRpm)) rpm").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: $session.config.theme.shiftRpm, in: 4500...7200, step: 100)
                    Toggle("Smooth gauge interpolation", isOn: $session.config.theme.smoothGauges)
                    Toggle("Keep screen awake while connected", isOn: $session.config.theme.keepScreenOn)
                }

                Section("Units") {
                    Picker("Unit System", selection: $session.config.unitSystem) {
                        ForEach(UnitSystem.allCases) { u in Text(u.rawValue).tag(u) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("App Diagnostics (MetricKit)") {
                    Text(metricKitObserver.lastDiagnosticSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Backup & Reset") {
                    Button("Copy config JSON to clipboard") {
                        UIPasteboard.general.string = session.exportBackupJSON()
                        backupMessage = "Configuration copied to clipboard."
                    }
                    Button("Restore config JSON from clipboard") {
                        if let txt = UIPasteboard.general.string, session.importBackupJSON(txt) {
                            backupMessage = "Configuration restored."
                        } else {
                            backupMessage = "Clipboard does not contain valid PulseOBD config JSON."
                        }
                    }
                    if let backupMessage {
                        Text(backupMessage).font(.caption).foregroundStyle(.orange)
                    }
                    Button("Restore default dashboard pages") { showRestorePagesConfirm = true }
                    Button("Reset all settings", role: .destructive) { showResetAllConfirm = true }
                }

                Section("Attributions") {
                    Text("3D car model: “2024 Hyundai Elantra N” by Ddiaz Design (sketchfab.com/ddiaz-design), CC BY-NC-SA 4.0.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Hyundai Mode 22 PIDs adapted from OBDb (CC-BY-SA-4.0). Font: Urbanist (SIL OFL 1.1).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
                Button("Restore Pages") { session.restoreDefaultPages() }
            }
            .confirmationDialog("Reset all settings and dashboards to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
                Button("Reset Everything", role: .destructive) { session.restoreAllDefaults() }
            }
        }
    }
}
