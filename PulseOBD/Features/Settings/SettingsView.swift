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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    AldrinHeaderBand(
                        lightLead: "System",
                        heavyFocus: "settings",
                        contextDim: "\(session.config.theme.appearanceMode.displayName) theme,",
                        contextBright: "\(session.config.theme.activeSignal.rawValue) signal",
                        palette: palette
                    )

                    appearanceAndSignalTray

                    connectionAndAdapterPlate

                    shiftAndUnitsPlate

                    storageAndSyncTray

                    diagnosticsAndBackupPlate

                    attributionsPlate

                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.top, DCFSpacing.sm)
            }
            .background(palette.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
                Button("Restore pages") { session.restoreDefaultPages() }
            }
            .confirmationDialog("Reset all settings and dashboards to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
                Button("Reset settings", role: .destructive) { session.restoreAllDefaults() }
            }
        }
    }

    // MARK: - Theme & Signal Selector (`Night / Day` + 6 Signals)

    private var appearanceAndSignalTray: some View {
        AldrinTray(palette: palette) {
            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    Text("Theme")
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)

                    HStack(spacing: DCFSpacing.xs) {
                        themeCardButton(mode: .opsDark, ground: Color(dcfString: "#000000"), plate: Color(dcfString: "#141416"), titleInk: Color(dcfString: "#f4f4f2"))
                        themeCardButton(mode: .calmLight, ground: Color(dcfString: "#e7e8ea"), plate: Color(dcfString: "#ffffff"), titleInk: Color(dcfString: "#0b0b0c"))
                    }
                }
            }

            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    HStack {
                        Text("Signal")
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Spacer()
                        Text(session.config.theme.activeSignal.rawValue)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }

                    HStack(spacing: DCFSpacing.sm) {
                        ForEach(AldrinSignal.allCases) { sig in
                            let isSelected = session.config.theme.activeSignal == sig
                            let swatchColor = sig.resolved(isDark: palette.isDark).signal
                            Button {
                                AldrinHaptics.select()
                                withAnimation(DCFMotion.fast(reduceMotion: reduceMotion)) {
                                    session.config.theme.signal = sig
                                }
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(swatchColor)
                                        .frame(width: 34, height: 34)
                                    if isSelected {
                                        Circle()
                                            .stroke(palette.ink, lineWidth: 2)
                                            .frame(width: 42, height: 42)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: DCFSpacing.touchTargetMin)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(sig.rawValue) signal")
                        }
                    }
                }
            }
        }
    }

    private func themeCardButton(mode: DCFAppearanceMode, ground: Color, plate: Color, titleInk: Color) -> some View {
        let isSelected = session.config.theme.appearanceMode == mode
        return Button {
            AldrinHaptics.select()
            withAnimation(DCFMotion.base(reduceMotion: reduceMotion)) {
                session.config.theme.appearanceMode = mode
            }
        } label: {
            VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous)
                    .fill(ground)
                    .frame(height: 52)
                    .overlay(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(plate)
                            .frame(width: 58, height: 28)
                            .overlay(alignment: .topLeading) {
                                Circle()
                                    .fill(session.config.theme.activeSignal.resolved(isDark: mode == .opsDark).signal)
                                    .frame(width: 6, height: 6)
                                    .padding(6)
                            }
                            .padding(6)
                    }

                HStack {
                    Text(mode.displayName)
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.ink)
                    }
                }
            }
            .padding(DCFSpacing.sm)
            .frame(maxWidth: .infinity)
            .background(palette.surface2, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous)
                    .stroke(isSelected ? palette.ink : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Adapter & Shift Plates

    private var connectionAndAdapterPlate: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                Text("Adapter and lifecycle")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)

                Button {
                    AldrinHaptics.tap()
                    session.isShowingConnectionSheet = true
                } label: {
                    HStack {
                        Text("OBD adapter")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                        Spacer()
                        Text(session.lifecycleState.shortLabel)
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.ink3)
                    }
                    .frame(minHeight: DCFSpacing.touchTargetMin)
                }
                .buttonStyle(.plain)

                Toggle("Adaptive timing (ATAT1)", isOn: $session.config.adaptiveTiming)
                    .font(DCFTypography.appBody)
                Toggle("Single-PID polling", isOn: $session.config.singlePidAdapters)
                    .font(DCFTypography.appBody)

                Text(AccessorySetupAvailability.statusSummary)
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
            }
        }
    }

    private var shiftAndUnitsPlate: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                Text("Instruments and units")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)

                AldrinSegmentedPills(
                    options: UnitSystem.allCases,
                    selection: $session.config.unitSystem,
                    label: { $0.rawValue },
                    palette: palette
                )

                Toggle("Shift light bar", isOn: $session.config.theme.shiftLight)
                    .font(DCFTypography.appBody)
                Toggle("Flash at shift point", isOn: $session.config.theme.shiftFlash)
                    .font(DCFTypography.appBody)

                HStack {
                    Text("Shift RPM")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                    Spacer()
                    Text("\(Int(session.config.theme.shiftRpm)) rpm")
                        .font(DCFTypography.rowNumeral)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                }
                Slider(value: $session.config.theme.shiftRpm, in: 4500...7200, step: 100)

                Toggle("Smooth 120 Hz interpolation", isOn: $session.config.theme.smoothGauges)
                    .font(DCFTypography.appBody)
                Toggle("Keep screen awake while connected", isOn: $session.config.theme.keepScreenOn)
                    .font(DCFTypography.appBody)
            }
        }
    }

    // MARK: - Storage, Notifications & Unified Sync Tray

    private var storageAndSyncTray: some View {
        let syncRatio = min(1.0, Double(session.syncStorageBytes) / Double(500 * 1024 * 1024))
        return AldrinTray(palette: palette) {
            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    Text("Trip retention and storage")
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)

                    HStack {
                        Text("\(tripRepository.trips.count) trips stored")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: tripRepository.totalStorageBytes, countStyle: .file))
                            .font(DCFTypography.rowNumeral)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink)
                    }

                    AldrinSegmentedBar(
                        progress: Double(tripRepository.trips.count) / Double(max(1, session.config.maxStoredTrips)),
                        segmentCount: 16,
                        palette: palette
                    )

                    Stepper("Retain up to \(session.config.maxStoredTrips) trips", value: $session.config.maxStoredTrips, in: 5...100, step: 5)
                        .font(DCFTypography.appBody)

                    Text("Latest completed trip is protected from automatic cleanup.")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }
            }

            AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    HStack {
                        Text("Notifications and sync")
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Spacer()
                        Text(notificationStatusLabel)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }

                    Button("Enable time-sensitive alerts") {
                        AldrinHaptics.tap()
                        Task {
                            let granted = await session.notificationManager.requestAuthorization()
                            syncStatusMessage = granted
                                ? "Critical alert notifications enabled."
                                : "Notification access not granted in iOS Settings."
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))

                    if !session.activeAnomalies.isEmpty {
                        Button("Clear pinned alerts") {
                            AldrinHaptics.tap()
                            session.clearSafetyNotifications()
                            syncStatusMessage = "Pinned anomaly alerts cleared."
                        }
                        .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                    }

                    Toggle("Local-only privacy mode", isOn: localOnlyBinding)
                        .font(DCFTypography.appBody)

                    if !session.config.isLocalOnlyPrivacyEnabled {
                        TextField("HTTPS sync endpoint URL", text: endpointURLBinding)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(DCFSpacing.sm)
                            .background(palette.surface2, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))
                    }

                    HStack {
                        Text("\(session.pendingSyncCount) pending")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: session.syncStorageBytes, countStyle: .file))
                            .font(DCFTypography.label)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
                    }
                    AldrinSegmentedBar(progress: syncRatio, segmentCount: 16, palette: palette)

                    Button("Flush sync queue") {
                        AldrinHaptics.tap()
                        Task {
                            let uploaded = await session.flushSyncQueueNow()
                            syncStatusMessage = session.config.isLocalOnlyPrivacyEnabled
                                ? "Local-only privacy mode is active."
                                : "Uploaded \(uploaded) queued envelope(s)."
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))

                    if let syncStatusMessage {
                        Text(syncStatusMessage)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.signalMark)
                    }
                }
            }
        }
    }

    private var diagnosticsAndBackupPlate: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                Text("Diagnostics and backup")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)

                Text(metricKitObserver.lastDiagnosticSummary)
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)

                HStack(spacing: DCFSpacing.sm) {
                    Button("Copy backup") {
                        AldrinHaptics.tap()
                        UIPasteboard.general.string = session.exportBackupJSON()
                        backupMessage = "Configuration copied to clipboard."
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))

                    Button("Restore backup") {
                        AldrinHaptics.tap()
                        if let txt = UIPasteboard.general.string, session.importBackupJSON(txt) {
                            backupMessage = "Configuration restored."
                        } else {
                            backupMessage = "Clipboard does not hold valid configuration JSON."
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                }

                if let backupMessage {
                    Text(backupMessage)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.signalMark)
                }

                HStack(spacing: DCFSpacing.sm) {
                    Button("Restore pages") { showRestorePagesConfirm = true }
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                        .frame(minHeight: 36)
                        .buttonStyle(.plain)

                    Spacer()

                    Button("Reset all settings", role: .destructive) { showResetAllConfirm = true }
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.danger)
                        .frame(minHeight: 36)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private var attributionsPlate: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                HStack(spacing: DCFSpacing.md) {
                    AJMonogramView(palette: palette, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aldrin's Design System · Instrument mode")
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Text("Urbanist type · \(session.config.theme.activeSignal.rawValue) signal · \(session.config.theme.appearanceMode.displayName)")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }
                }
                Text("3D car model: 2024 Hyundai Elantra N by Ddiaz Design (sketchfab.com/ddiaz-design), CC BY-NC-SA 4.0.")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
                Text("Hyundai Mode 22 PIDs adapted from OBDb (CC-BY-SA-4.0). Font: Urbanist (SIL OFL 1.1).")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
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
