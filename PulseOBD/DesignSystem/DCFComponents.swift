import SwiftUI

struct DCFButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary }
    let variant: Variant
    let palette: DCFPalette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DCFTypography.buttonLabel)
            .padding(.horizontal, DCFSpacing.md)
            .frame(minHeight: DCFSpacing.touchTargetMin)
            .background(backgroundView)
            .foregroundStyle(variant == .primary ? palette.onAccent : palette.ink)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(variant == .secondary ? palette.line : Color.clear, lineWidth: DCFRadius.borderWidth)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.40)
            .animation(DCFMotion.fast(reduceMotion: reduceMotion), value: configuration.isPressed)
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch variant {
        case .primary: palette.accent
        case .secondary: palette.surface2
        }
    }
}

struct DCFIconButton: View {
    let systemName: String
    let accessibilityLabelText: String
    let palette: DCFPalette
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(palette.ink)
                .frame(width: DCFSpacing.touchTargetMin, height: DCFSpacing.touchTargetMin)
                .background(palette.surface2, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabelText)
    }
}

/// K-04 Warning Card: solid with danger/warning tint (8-16% opacity), icon, cause/impact/action in fixed order.
struct DCFWarningCard: View {
    let isCritical: Bool
    let cause: String
    let impact: String
    let actionTitle: String?
    let palette: DCFPalette
    var onAction: (() -> Void)?

    private var statusColor: Color { isCritical ? palette.danger : palette.warning }

    var body: some View {
        HStack(alignment: .top, spacing: DCFSpacing.sm) {
            Image(systemName: isCritical ? "exclamationmark.octagon" : "exclamationmark.triangle")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(statusColor)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                Text(cause)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                Text(impact)
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink2)
                if let actionTitle, let onAction {
                    Button(actionTitle, action: onAction)
                        .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                        .padding(.top, DCFSpacing.xs)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(DCFSpacing.md)
        .background(statusColor.opacity(0.12), in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous)
                .stroke(statusColor.opacity(0.35), lineWidth: DCFRadius.borderWidth)
        )
    }
}

/// K-14 Section Marker: numbered marker (`00.1`) in ink-3 + sentence-case title + dashed hairline.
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

/// K-13 Empty state (W-13): states what will appear and one action to create it.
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
                .font(DCFTypography.body)
                .foregroundStyle(palette.ink2)
            Button(actionTitle, action: onAction)
                .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))
                .padding(.top, DCFSpacing.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DCFSpacing.md)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous)
                .stroke(palette.line, lineWidth: DCFRadius.borderWidth)
        )
    }
}
