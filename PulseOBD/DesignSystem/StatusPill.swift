import SwiftUI

/// Borderless `surface` / `glassFill` capsule status pill: status icon + color dot beside plain text.
struct ConnectionStatusPill: View {
    let state: SessionLifecycleState
    let samplingHz: Double
    let palette: DCFPalette
    var action: () -> Void

    private var statusMeta: (icon: String, color: Color) {
        switch state {
        case .connected: return ("checkmark.circle", palette.success)
        case .recording(_, let kind): return (kind == .simulator ? "waveform.circle" : "record.circle", palette.signalMark)
        case .scanning, .connecting: return ("dot.radiowaves.left.and.right", palette.warning)
        case .interrupted: return ("exclamationmark.triangle", palette.warning)
        case .replaying: return ("play.circle", palette.info)
        case .error: return ("xmark.octagon", palette.danger)
        case .idle: return ("circle.dashed", palette.ink3)
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DCFSpacing.xs) {
                Circle()
                    .fill(statusMeta.color)
                    .frame(width: 7, height: 7)
                Text(state.shortLabel)
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                if state.isLiveOrSimulated && samplingHz > 0 {
                    Text(String(format: "%.0f Hz", samplingHz))
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink2)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(palette.ink2)
            }
            .padding(.horizontal, DCFSpacing.md)
            .frame(minHeight: DCFSpacing.touchTargetMin)
            .background(palette.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Adapter connection")
        .accessibilityValue(state.shortLabel)
    }
}

struct DiagnosticBadge: View {
    let title: String
    let icon: String
    let color: Color
    var foregroundColor: Color? = nil

    var body: some View {
        HStack(spacing: DCFSpacing.xxs) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(color)
            Text(title)
                .font(DCFTypography.label)
                .foregroundStyle(foregroundColor ?? color)
        }
        .padding(.horizontal, DCFSpacing.xs)
        .frame(minHeight: 28)
        .background(color.opacity(0.14), in: Capsule())
    }
}
