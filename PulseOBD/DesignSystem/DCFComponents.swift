import SwiftUI

/// Primary actions use `action` (`#F4F4F2` on Night / `#0B0B0C` on Day); secondary uses `glassFill` with zero borders.
struct DCFButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary }
    let variant: Variant
    let palette: DCFPalette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DCFTypography.buttonLabel)
            .padding(.horizontal, DCFSpacing.lg)
            .frame(minHeight: 48)
            .background(backgroundView)
            .foregroundStyle(variant == .primary ? palette.onAction : palette.ink)
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.40)
            .animation(DCFMotion.fast(reduceMotion: reduceMotion), value: configuration.isPressed)
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch variant {
        case .primary: palette.action
        case .secondary: palette.glassFill
        }
    }
}

struct DCFIconButton: View {
    let systemName: String
    let accessibilityLabelText: String
    let palette: DCFPalette
    var usesActionFill: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(usesActionFill ? palette.onAction : palette.ink)
                .frame(width: DCFSpacing.touchTargetMin, height: DCFSpacing.touchTargetMin)
                .background(usesActionFill ? palette.action : palette.glassFill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabelText)
    }
}

/// Fault-first alert plate (`a-k-alert`): shows only when a fault or active notice exists.
/// Danger color appears only on corner indicator dot and status icon/dot beside text; action button uses `action`.
struct DCFWarningCard: View {
    let isCritical: Bool
    let cause: String
    let impact: String
    let actionTitle: String?
    let palette: DCFPalette
    var onAction: (() -> Void)?

    private var statusColor: Color { isCritical ? palette.danger : palette.warning }

    var body: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            HStack(alignment: .center, spacing: DCFSpacing.xs) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Image(systemName: isCritical ? "exclamationmark.octagon" : "exclamationmark.triangle")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(statusColor)
                Text(isCritical ? "Fault detected" : "Attention")
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink2)
                Spacer()
            }

            Text(cause)
                .font(DCFTypography.cardTitle)
                .foregroundStyle(palette.ink)

            Text(impact)
                .font(DCFTypography.appBody)
                .foregroundStyle(palette.ink2)

            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))
                    .padding(.top, DCFSpacing.xxs)
            }
        }
        .padding(DCFSpacing.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isCritical ? palette.dangerTint : palette.surface,
            in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous)
        )
    }
}

/// Borderless dashed hairline section divider with two-tone header.
struct DCFSectionMarker: View {
    let number: String
    let title: String
    let palette: DCFPalette

    var body: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
            HStack(spacing: DCFSpacing.xs) {
                Text(number)
                    .font(DCFTypography.monoCaption)
                    .foregroundStyle(palette.ink3)
                Text(title)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                Spacer()
            }
            Rectangle()
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(palette.line)
                .frame(height: 1)
        }
    }
}

/// Borderless empty-state plate (`surface`, `radius-md`) with one action.
struct DCFEmptyCard: View {
    let title: String
    let message: String
    let actionTitle: String
    let palette: DCFPalette
    var onAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            Text(title)
                .font(DCFTypography.cardTitle)
                .foregroundStyle(palette.ink)
            Text(message)
                .font(DCFTypography.appBody)
                .foregroundStyle(palette.ink2)
            Button(actionTitle, action: onAction)
                .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))
                .padding(.top, DCFSpacing.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DCFSpacing.cardPad)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
    }
}
