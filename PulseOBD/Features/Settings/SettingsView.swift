import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var metricKitObserver: MetricKitObserver
    let palette: DCFPalette

    @State private var backupMessage: String?
    @State private var syncStatusMessage: String?
    @State private var showRestorePagesConfirm = false
    @State private var showResetAllConfirm = false

    private var localOnlyBinding: Binding<Bool> {
        Binding(
            get: { session.config.isLocalOnlyPrivacyEnabled },
            set: { session.config.localOnlyPrivacyMode = $0 }
        )
    }

    private var endpointURLBinding: Binding<String> {
        Binding(
            get: { session.config.cloudSyncEndpointURL ?? "" },
            set: { session.config.cloudSyncEndpointURL = $0.isEmpty ? nil : $0 }
        )
    }

    private var signalBinding: Binding<AldrinSignal> {
        Binding(
            get: { session.config.theme.activeSignal },
            set: { session.config.theme.signal = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AldrinHeaderBand(
                        lightLead: "System",
                        heavyFocus: "settings",
                        contextDim: "\(session.config.theme.appearanceMode.displayName) theme,",
                        contextBright: "\(session.config.theme.activeSignal.rawValue) signal",
                        palette: palette
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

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

                Section("Notifications and sync") {
                    LabeledContent("Safety notifications", value: notificationStatusLabel)
                    Button("Enable time-sensitive alerts") {
                        Task {
                            let granted = await session.notificationManager.requestAuthorization()
                            syncStatusMessage = granted
                                ? "Critical alert notifications enabled."
                                : "Notification access not granted in iOS Settings."
                        }
                    }
                    if !session.activeAnomalies.isEmpty {
                        Button("Clear pinned safety alerts") {
                            session.clearSafetyNotifications()
                            syncStatusMessage = "Pinned anomaly alerts cleared."
                        }
                    }
                    Toggle("Local-only privacy mode", isOn: localOnlyBinding)
                    if !session.config.isLocalOnlyPrivacyEnabled {
                        TextField("HTTPS sync endpoint URL", text: endpointURLBinding)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    LabeledContent("Pending sync envelopes", value: "\(session.pendingSyncCount)")
                    LabeledContent(
                        "Sync queue size",
                        value: ByteCountFormatter.string(fromByteCount: session.syncStorageBytes, countStyle: .file)
                    )
                    Button("Flush pending sync queue") {
                        Task {
                            let uploaded = await session.flushSyncQueueNow()
                            syncStatusMessage = session.config.isLocalOnlyPrivacyEnabled
                                ? "Local-only privacy mode is active; uploads stay disabled."
                                : "Uploaded \(uploaded) queued envelope(s)."
                        }
                    }
                    if let syncStatusMessage {
                        Text(syncStatusMessage)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.info)
                    }
                }

                Section("Appearance and shift light") {
                    Picker("Theme", selection: $session.config.theme.appearanceMode) {
                        ForEach(DCFAppearanceMode.allCases) { m in Text(m.displayName).tag(m) }
                    }
                    .pickerStyle(.segmented)

                    Picker("Signal", selection: signalBinding) {
                        ForEach(AldrinSignal.allCases) { sig in
                            HStack(spacing: DCFSpacing.xs) {
                                Circle()
                                    .fill(sig.resolved(isDark: palette.isDark).signal)
                                    .frame(width: 10, height: 10)
                                Text(sig.rawValue)
                            }
                            .tag(sig)
                        }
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
                    HStack(spacing: DCFSpacing.md) {
                        AJMonogramView(palette: palette, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Aldrin's Design System · Instrument mode")
                                .font(DCFTypography.cardTitle)
                                .foregroundStyle(palette.ink)
                            Text("Urbanist type · \(session.config.theme.activeSignal.rawValue) signal")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }
                    }
                    Text("3D car model: 2024 Hyundai Elantra N by Ddiaz Design (sketchfab.com/ddiaz-design), CC BY-NC-SA 4.0.")
                        .font(DCFTypography.label).foregroundStyle(palette.ink2)
                    Text("Hyundai Mode 22 PIDs adapted from OBDb (CC-BY-SA-4.0). Font: Urbanist (SIL OFL 1.1).")
                        .font(DCFTypography.label).foregroundStyle(palette.ink2)
                }

                Section {
                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
                Button("Restore pages") { session.restoreDefaultPages() }
            }
            .confirmationDialog("Reset all settings and dashboards to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
                Button("Reset settings", role: .destructive) { session.restoreAllDefaults() }
            }
        }
    }

    private var notificationStatusLabel: String {
        switch session.notificationManager.authorizationStatus {
        case .authorized: return "Enabled"
        case .provisional: return "Provisional"
        case .ephemeral: return "Ephemeral"
        case .denied: return "Denied"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }
}
