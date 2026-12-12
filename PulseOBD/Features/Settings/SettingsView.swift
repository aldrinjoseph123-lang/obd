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
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass

    private var driveGridColumns: [GridItem] {
        let count = (vSizeClass == .compact || hSizeClass == .regular) ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    private var detailedUnits: DetailedUnitPrefs {
        session.config.activeUnits
    }

    private func setUnit(_ keyPath: WritableKeyPath<DetailedUnitPrefs, String>, _ val: String) {
        var next = session.config.activeUnits
        next[keyPath: keyPath] = val
        session.config.detailedUnits = next
        if next.temperature == "°F" || next.speed == "mph" {
            session.config.unitSystem = .us
        } else {
            session.config.unitSystem = .metric
        }
    }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sectionCaption("UNITS")
                unitsSectionCard

                sectionCaption("DRIVE MODE")
                driveModeGrid

                sectionCaption("DISPLAY")
                displaySectionCard

                sectionCaption("ADAPTER & TELEMETRY")
                adapterSectionCard

                sectionCaption("STORAGE, SYNC & BACKUP")
                storageAndBackupCard

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .confirmationDialog("Restore default dashboard pages?", isPresented: $showRestorePagesConfirm, titleVisibility: .visible) {
            Button("Restore pages") { session.restoreDefaultPages() }
        }
        .confirmationDialog("Reset all settings and dashboards to defaults?", isPresented: $showResetAllConfirm, titleVisibility: .visible) {
            Button("Reset settings", role: .destructive) { session.restoreAllDefaults() }
        }
    }

    private func sectionCaption(_ text: String) -> some View {
        Text(text)
            .font(DCFTypography.urbanist(11, weight: .medium))
            .tracking(1.4)
            .foregroundStyle(palette.ink3)
            .padding(.top, 4)
    }

    // MARK: - 1. Units (`11-settings-top.png`)

    private var unitsSectionCard: some View {
        PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    presetPill("All metric", active: detailedUnits == .allMetric) {
                        session.config.unitSystem = .metric
                        session.config.detailedUnits = .allMetric
                    }
                    presetPill("All US", active: detailedUnits == .allUS) {
                        session.config.unitSystem = .us
                        session.config.detailedUnits = .allUS
                    }
                }

                unitGroup("Temperature", options: ["°C", "°F"], selected: detailedUnits.temperature) {
                    setUnit(\.temperature, $0)
                }
                unitDivider
                unitGroup("Speed & distance", options: ["km/h", "mph"], selected: detailedUnits.speed) {
                    setUnit(\.speed, $0)
                }
                unitDivider
                unitGroup("Boost", options: ["bar", "psi", "kPa"], selected: detailedUnits.boost) {
                    setUnit(\.boost, $0)
                }
                unitDivider
                unitGroup("Other pressures", options: ["kPa", "bar", "psi"], selected: detailedUnits.otherPressures) {
                    setUnit(\.otherPressures, $0)
                }
                unitDivider
                unitGroup("Fuel economy", options: ["L/100km", "km/L", "mpg (US)", "mpg (UK)"], selected: detailedUnits.fuelEconomy) {
                    setUnit(\.fuelEconomy, $0)
                }
                unitDivider
                unitGroup("Fuel volume", options: ["Litres", "US gallons"], selected: detailedUnits.fuelVolume) {
                    setUnit(\.fuelVolume, $0)
                }
                unitDivider
                unitGroup("Air flow", options: ["g/s", "lb/min"], selected: detailedUnits.airFlow) {
                    setUnit(\.airFlow, $0)
                }
                unitDivider
                unitGroup("Torque", options: ["N·m", "lb·ft"], selected: detailedUnits.torque) {
                    setUnit(\.torque, $0)
                }
                unitDivider
                unitGroup("Power", options: ["hp", "kW", "PS"], selected: detailedUnits.power) {
                    setUnit(\.power, $0)
                }
            }
        }
    }

    private func presetPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AldrinHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(DCFTypography.urbanist(14, weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Capsule().fill(active ? palette.surface2 : Color.clear))
                .overlay(Capsule().stroke(active ? palette.ink : palette.glassEdge, lineWidth: active ? 1.2 : 0.9))
        }
        .buttonStyle(.plain)
    }

    private func unitGroup(_ title: String, options: [String], selected: String, onSelect: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DCFTypography.urbanist(14, weight: .regular))
                .foregroundStyle(palette.ink)
            PulseFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(options, id: \.self) { opt in
                    let active = selected == opt
                    Button {
                        AldrinHaptics.select()
                        onSelect(opt)
                    } label: {
                        Text(opt)
                            .font(DCFTypography.urbanist(13, weight: active ? .medium : .regular))
                            .foregroundStyle(active ? palette.onAction : palette.ink2)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(active ? palette.action : palette.surface2))
                            .overlay(Capsule().stroke(palette.glassEdge, lineWidth: active ? 0 : 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var unitDivider: some View {
        Rectangle().fill(palette.line).frame(height: 1)
    }

    // MARK: - 2. Drive Mode Grid (`11-settings-drivemode-display.png`)

    private var driveModeGrid: some View {
        LazyVGrid(columns: driveGridColumns, spacing: 12) {
            ForEach(PulseDriveMode.allCases) { mode in
                let isSelected = session.config.theme.activeDriveMode == mode
                let titleColor: Color = palette.isDark ? .white : Color(dcfString: "#111214")
                Button {
                    AldrinHaptics.select()
                    withAnimation(DCFMotion.base(reduceMotion: reduceMotion)) {
                        session.config.theme.driveMode = mode
                        session.config.theme.signal = mode.defaultSignal
                    }
                } label: {
                    ZStack(alignment: .bottomLeading) {
                        PulseModeArtworkThumbnail(
                            mode: mode,
                            isDark: palette.isDark,
                            elantraNBranding: session.config.theme.isElantraNBrandingEnabled
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Spacer()
                                if isSelected {
                                    Circle()
                                        .fill(palette.isDark ? mode.dotColor(isDark: true) : Color(dcfString: "#111214"))
                                        .frame(width: 9, height: 9)
                                }
                            }
                            Spacer()
                            if mode == .n && session.config.theme.isElantraNBrandingEnabled {
                                PulseNMonogram(accentColor: mode.dotColor(isDark: palette.isDark), isDark: palette.isDark)
                            } else {
                                Text(mode.rawValue)
                                    .font(DCFTypography.urbanist(13, weight: .semibold))
                                    .tracking(1.6)
                                    .foregroundStyle(titleColor)
                            }
                            Text(mode.subtitle)
                                .font(DCFTypography.urbanist(11, weight: .regular))
                                .foregroundStyle(titleColor.opacity(0.76))
                                .lineLimit(1)
                        }
                        .padding(12)
                    }
                    .frame(height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(isSelected ? palette.ink : palette.glassEdge, lineWidth: isSelected ? 1.6 : 0.8)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 3. Display Section (`11-settings-drivemode-display.png`)

    private var displaySectionCard: some View {
        PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Appearance")
                        .font(DCFTypography.urbanist(15, weight: .regular))
                        .foregroundStyle(palette.ink)
                    HStack(spacing: 8) {
                        ForEach(DCFAppearanceMode.allCases) { mode in
                            let active = session.config.theme.appearanceMode == mode
                            Button {
                                AldrinHaptics.select()
                                withAnimation(DCFMotion.base(reduceMotion: reduceMotion)) {
                                    session.config.theme.appearanceMode = mode
                                }
                            } label: {
                                Text(mode.settingsLabel)
                                    .font(DCFTypography.urbanist(13, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? palette.onAction : palette.ink2)
                                    .padding(.horizontal, 16)
                                    .frame(height: 36)
                                    .background(Capsule().fill(active ? palette.action : palette.surface2))
                                    .overlay(Capsule().stroke(palette.glassEdge, lineWidth: active ? 0 : 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                unitDivider

                Toggle(isOn: Binding(
                    get: { session.config.theme.isElantraNBrandingEnabled },
                    set: { session.config.theme.elantraNBranding = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Elantra N branding")
                            .font(DCFTypography.urbanist(15, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text("N palette, N monogram and the blue/red livery stripe. The track mode is called N")
                            .font(DCFTypography.urbanist(12, weight: .regular))
                            .foregroundStyle(palette.ink3)
                    }
                }
                .tint(palette.accent)

                unitDivider

                Toggle(isOn: Binding(
                    get: { session.config.theme.isGlassBlurEnabled },
                    set: { session.config.theme.glassBlur = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Glass blur")
                            .font(DCFTypography.urbanist(15, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text("Frosted panels over the mode artwork. Turn off to save battery")
                            .font(DCFTypography.urbanist(12, weight: .regular))
                            .foregroundStyle(palette.ink3)
                    }
                }
                .tint(palette.accent)

                unitDivider

                Toggle(isOn: Binding(
                    get: { session.config.theme.shouldOpenInDriveView },
                    set: { session.config.theme.openInDriveView = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open in drive view")
                            .font(DCFTypography.urbanist(15, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text("Start full screen on the dashboard, ready to use as a second display")
                            .font(DCFTypography.urbanist(12, weight: .regular))
                            .foregroundStyle(palette.ink3)
                    }
                }
                .tint(palette.accent)

                unitDivider

                Toggle("Shift light bar", isOn: $session.config.theme.shiftLight)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
                Toggle("Flash at shift point", isOn: $session.config.theme.shiftFlash)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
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
                    .tint(palette.accent)
                Toggle("Smooth 120 Hz interpolation", isOn: $session.config.theme.smoothGauges)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
                Toggle("Keep screen awake while connected", isOn: $session.config.theme.keepScreenOn)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
            }
        }
    }

    // MARK: - 4. Adapter & Lifecycle

    private var adapterSectionCard: some View {
        PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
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
                }
                .buttonStyle(.plain)

                Toggle("Adaptive timing (ATAT1)", isOn: $session.config.adaptiveTiming)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
                Toggle("Single-PID polling", isOn: $session.config.singlePidAdapters)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)
                Text(AccessorySetupAvailability.statusSummary)
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink3)
            }
        }
    }

    // MARK: - 5. Storage, Sync & Backup

    private var storageAndBackupCard: some View {
        PulseGlassCard(palette: palette, cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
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

                Stepper("Retain up to \(session.config.maxStoredTrips) trips", value: $session.config.maxStoredTrips, in: 5...100, step: 5)
                    .font(DCFTypography.appBody)

                Toggle("Local-only privacy mode", isOn: localOnlyBinding)
                    .font(DCFTypography.appBody)
                    .tint(palette.accent)

                if !session.config.isLocalOnlyPrivacyEnabled {
                    TextField("HTTPS sync endpoint URL", text: endpointURLBinding)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(palette.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Text(metricKitObserver.lastDiagnosticSummary)
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink3)

                HStack(spacing: 10) {
                    Button("Copy backup") {
                        AldrinHaptics.tap()
                        UIPasteboard.general.string = session.exportBackupJSON()
                        backupMessage = "Configuration copied to clipboard."
                    }
                    .font(DCFTypography.urbanist(14, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(Capsule().fill(palette.surface2))

                    Button("Restore backup") {
                        AldrinHaptics.tap()
                        if let txt = UIPasteboard.general.string, session.importBackupJSON(txt) {
                            backupMessage = "Configuration restored."
                        } else {
                            backupMessage = "Clipboard does not hold valid JSON."
                        }
                    }
                    .font(DCFTypography.urbanist(14, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(Capsule().fill(palette.surface2))
                }

                if let backupMessage {
                    Text(backupMessage)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.accent)
                }

                HStack {
                    Button("Restore pages") { showRestorePagesConfirm = true }
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                    Spacer()
                    Button("Reset all settings", role: .destructive) { showResetAllConfirm = true }
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.danger)
                }
                .padding(.top, 4)
            }
        }
    }
}
