import SwiftUI
import UIKit
import AudioToolbox

struct AlertsView: View {
    @EnvironmentObject private var session: SessionManager
    let palette: DCFPalette

    @State private var warnOutOfRangeGlobal = true
    @State private var editingRule: AlertRule?
    @State private var showNewSensorPicker = false
    @State private var testFeedbackBanner: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Alerts watch sensors in the background whenever you're connected and beep / vibrate when a limit is crossed.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)

                HStack(spacing: 10) {
                    Button {
                        AldrinHaptics.tap()
                        showNewSensorPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                            Text("New alert")
                        }
                        .font(DCFTypography.buttonLabel)
                        .foregroundStyle(palette.onAction)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.action))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                        AudioServicesPlaySystemSound(1057)
                        withAnimation {
                            testFeedbackBanner = "Alert chime & haptic verified."
                        }
                    } label: {
                        Text("Test alert")
                            .font(DCFTypography.urbanist(15, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                            .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }

                if let testFeedbackBanner {
                    PulseGlassCard(palette: palette, cornerRadius: 14, padding: 12) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.success)
                            Text(testFeedbackBanner)
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Button("Dismiss") { self.testFeedbackBanner = nil }
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }
                    }
                }

                Text("BUILT-IN HEALTH CHECKS")
                    .font(DCFTypography.urbanist(11, weight: .medium))
                    .tracking(1.4)
                    .foregroundStyle(palette.ink3)
                    .padding(.top, 4)

                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 0) {
                    VStack(spacing: 0) {
                        Toggle(isOn: $warnOutOfRangeGlobal) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Warn me when a reading leaves its normal range")
                                    .font(DCFTypography.urbanist(15, weight: .regular))
                                    .foregroundStyle(palette.ink)
                                Text("Amber = caution, red = critical (vibrates once). Cold-oil rev advice and lean-at-full-throttle included.")
                                    .font(DCFTypography.urbanist(12, weight: .regular))
                                    .foregroundStyle(palette.ink3)
                            }
                        }
                        .tint(palette.action)
                        .padding(16)

                        ForEach(session.config.alerts) { rule in
                            if let sensor = session.sensor(for: rule.sensorId) {
                                Rectangle().fill(palette.line).frame(height: 1).padding(.horizontal, 16)
                                alertRuleRow(rule: rule, sensor: sensor)
                            }
                        }
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showNewSensorPicker) {
            PulseSensorPickerSheet(
                title: "Choose sensor for alert",
                multiSelect: false,
                initialSelection: [],
                palette: palette
            ) { ids in
                if let sid = ids.first, let sensor = session.sensor(for: sid) {
                    editingRule = AlertRule(
                        sensorId: sid,
                        enabled: true,
                        limitHigh: sensor.criticalHigh ?? sensor.cautionHigh ?? sensor.maxValue,
                        limitLow: nil,
                        vibrate: true,
                        sound: true
                    )
                }
            }
            .environmentObject(session)
        }
        .sheet(item: $editingRule) { rule in
            AlertRuleEditSheet(
                rule: rule,
                sensor: session.sensor(for: rule.sensorId),
                palette: palette,
                unitSystem: session.config.unitSystem
            ) { saved in
                if let idx = session.config.alerts.firstIndex(where: { $0.id == saved.id }) {
                    session.config.alerts[idx] = saved
                } else {
                    session.config.alerts.append(saved)
                }
            }
        }
    }

    private func alertRuleRow(rule: AlertRule, sensor: OBDSensor) -> some View {
        let idx = session.config.alerts.firstIndex(where: { $0.id == rule.id })
        return HStack(spacing: 12) {
            Button {
                AldrinHaptics.tap()
                editingRule = rule
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sensor.shortLabel)
                        .font(DCFTypography.urbanist(15, weight: .regular))
                        .foregroundStyle(palette.ink)
                    Text(thresholdSummary(rule: rule, sensor: sensor))
                        .font(DCFTypography.urbanist(12, weight: .regular))
                        .foregroundStyle(palette.ink3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if let idx {
                Toggle("", isOn: $session.config.alerts[idx].enabled)
                    .labelsHidden()
                    .tint(palette.action)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func thresholdSummary(rule: AlertRule, sensor: OBDSensor) -> String {
        let u = sensor.displayUnit(session.config.unitSystem)
        var parts: [String] = []
        if let lo = rule.limitLow {
            parts.append("< \(String(format: "%.\(sensor.decimals)f", sensor.displayValue(lo, unitSystem: session.config.unitSystem))) \(u)")
        }
        if let hi = rule.limitHigh {
            parts.append("> \(String(format: "%.\(sensor.decimals)f", sensor.displayValue(hi, unitSystem: session.config.unitSystem))) \(u)")
        }
        return "Critical \(parts.joined(separator: " · "))"
    }
}

private struct AlertRuleEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AlertRule
    @State private var triggerAbove: Bool
    @State private var thresholdText: String
    let sensor: OBDSensor?
    let palette: DCFPalette
    let unitSystem: UnitSystem
    let onSave: (AlertRule) -> Void

    init(rule: AlertRule, sensor: OBDSensor?, palette: DCFPalette, unitSystem: UnitSystem, onSave: @escaping (AlertRule) -> Void) {
        _draft = State(initialValue: rule)
        let isAbove = rule.limitHigh != nil || rule.limitLow == nil
        _triggerAbove = State(initialValue: isAbove)
        let val = isAbove ? (rule.limitHigh ?? sensor?.maxValue ?? 100) : (rule.limitLow ?? sensor?.minValue ?? 0)
        _thresholdText = State(initialValue: String(format: "%.0f", val))
        self.sensor = sensor
        self.palette = palette
        self.unitSystem = unitSystem
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Alert: \(sensor?.name ?? draft.sensorId)")
                .font(DCFTypography.urbanist(20, weight: .regular))
                .foregroundStyle(palette.ink)
                .padding(.top, 12)

            VStack(alignment: .leading, spacing: 8) {
                Text("Trigger when value is")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)
                HStack(spacing: 10) {
                    directionButton("Above", active: triggerAbove) { triggerAbove = true }
                    directionButton("Below", active: !triggerAbove) { triggerAbove = false }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Threshold")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
                HStack {
                    TextField("Threshold", text: $thresholdText)
                        .keyboardType(.decimalPad)
                        .font(DCFTypography.body)
                    Text(sensor?.displayUnit(unitSystem) ?? "")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface2))
            }

            Toggle("Sound", isOn: $draft.sound).tint(palette.action)
            Toggle("Vibrate", isOn: $draft.vibrate).tint(palette.action)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                    .padding(.trailing, 14)

                Button {
                    let parsed = Double(thresholdText) ?? (triggerAbove ? (sensor?.maxValue ?? 100) : (sensor?.minValue ?? 0))
                    var updated = draft
                    if triggerAbove {
                        updated.limitHigh = parsed
                    } else {
                        updated.limitLow = parsed
                    }
                    onSave(updated)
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
        .background(palette.surface.ignoresSafeArea())
        .presentationDetents([.height(420)])
    }

    private func directionButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AldrinHaptics.tap()
            action()
        } label: {
            Text(title)
                .font(DCFTypography.buttonLabel)
                .foregroundStyle(active ? palette.onAction : palette.ink)
                .padding(.horizontal, 20)
                .frame(height: 40)
                .background(Capsule().fill(active ? palette.action : palette.surface2))
                .overlay(Capsule().stroke(palette.line, lineWidth: active ? 0 : 1))
        }
        .buttonStyle(.plain)
    }
}
