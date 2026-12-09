import SwiftUI

/// K-08 Chip / Connection pill following C-10 (status never carried by color alone: always paired with icon & label)
/// and L-12 (44x44 minimum touch target).
struct ConnectionStatusPill: View {
    let state: SessionLifecycleState
    let samplingHz: Double
    let palette: DCFPalette
    var action: () -> Void

    private var statusMeta: (icon: String, color: Color) {
        switch state {
        case .connected: return ("checkmark.circle", palette.success)
        case .recording(_, let kind): return (kind == .simulator ? "waveform.circle" : "record.circle", palette.danger)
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
                Image(systemName: statusMeta.icon)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(statusMeta.color)
                Text(state.shortLabel)
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                if state.isLiveOrSimulated && samplingHz > 0 {
                    Text(String(format: "%.0f Hz", samplingHz))
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink3)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(palette.ink2)
            }
            .padding(.horizontal, DCFSpacing.sm)
            .frame(minHeight: DCFSpacing.touchTargetMin)
            .background(palette.surface, in: Capsule())
            .overlay(Capsule().stroke(palette.line, lineWidth: DCFRadius.borderWidth))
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

    var body: some View {
        HStack(spacing: DCFSpacing.xxs) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .regular))
            Text(title)
                .font(DCFTypography.labelMedium)
        }
        .padding(.horizontal, DCFSpacing.xs)
        .frame(minHeight: 28)
        .background(color.opacity(0.12), in: Capsule())
        .foregroundStyle(color)
    }
}
