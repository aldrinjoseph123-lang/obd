import SwiftUI

struct ConnectionStatusPill: View {
    let state: SessionLifecycleState
    let samplingHz: Double
    let accent: Color
    var action: () -> Void

    private var dotColor: Color {
        switch state {
        case .connected: return .green
        case .recording(_, let kind): return kind == .simulator ? accent : .red
        case .scanning, .connecting: return .orange
        case .interrupted: return .yellow
        case .replaying: return .purple
        case .error: return .red
        case .idle: return .secondary
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                Text(state.shortLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if state.isLiveOrSimulated && samplingHz > 0 {
                    Text(String(format: "%.0f Hz", samplingHz))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(PulseSurface.cardBackground, in: Capsule())
            .overlay(Capsule().stroke(PulseSurface.separator.opacity(0.45), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("OBD Connection status")
        .accessibilityValue(state.shortLabel)
    }
}

struct DiagnosticBadge: View {
    let title: String
    let color: Color

    var body: some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
    }
}
