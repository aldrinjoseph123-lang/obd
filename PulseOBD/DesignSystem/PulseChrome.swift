import SwiftUI

// MARK: - Section Destinations (Android Drawer Parity)

enum PulseNavSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case liveData = "Live data"
    case liveGraphs = "Live graphs"
    case trips = "Trips"
    case alerts = "Alerts"
    case customPids = "Custom PIDs"
    case connection = "Connection"
    case settings = "Settings"

    var id: String { rawValue }

    var groupTitle: String {
        switch self {
        case .dashboard, .liveData, .liveGraphs, .trips: return "LIVE"
        case .alerts, .customPids, .connection, .settings: return "SETUP"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .liveData: return "list.bullet"
        case .liveGraphs: return "chart.xyaxis.line"
        case .trips: return "clock.arrow.circlepath"
        case .alerts: return "bell.fill"
        case .customPids: return "wrench.and.screwdriver.fill"
        case .connection: return "antenna.radiowaves.left.and.right"
        case .settings: return "gearshape.fill"
        }
    }

    static let liveItems: [PulseNavSection] = [.dashboard, .liveData, .liveGraphs, .trips]
    static let setupItems: [PulseNavSection] = [.alerts, .customPids, .connection, .settings]
}

// MARK: - Chamfered / Glass Shapes

struct PulseChamferedRect: InsettableShape {
    var corner: CGFloat = 14
    var notch: CGFloat = 10
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> PulseChamferedRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let n = min(notch, min(r.width, r.height) * 0.25)
        let c = min(corner, min(r.width, r.height) * 0.22)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + n, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - n))
        p.addLine(to: CGPoint(x: r.maxX - n, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + n))
        p.closeSubpath()
        return p
    }
}

struct PulseCardShape: InsettableShape {
    var isChamfered: Bool
    var cornerRadius: CGFloat = 18
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> PulseCardShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        if isChamfered {
            return PulseChamferedRect(corner: max(8, cornerRadius * 0.6), notch: 10, insetAmount: insetAmount).path(in: rect)
        }
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .inset(by: insetAmount)
            .path(in: rect)
    }
}

struct PulseGlassCard<Content: View>: View {
    let palette: DCFPalette
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 16
    var borderColor: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: cornerRadius)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if palette.glassBlur {
                    shape
                        .fill(palette.glassFill)
                        .background(
                            shape.fill(palette.isDark ? Material.ultraThinMaterial : Material.regularMaterial)
                                .opacity(palette.isDark ? 0.55 : 0.70)
                        )
                } else {
                    shape.fill(palette.surface)
                }
            }
            .overlay(
                shape.stroke(borderColor ?? palette.glassEdge, lineWidth: 0.9)
            )
            .clipShape(shape)
    }
}

// MARK: - Persistent Header (`[=] [N] Title [• ECO] [• Car off] [⛶]`)

struct PulsePersistentHeader: View {
    let title: String?
    let lifecycleState: SessionLifecycleState
    let driveMode: PulseDriveMode
    let elantraNBranding: Bool
    let palette: DCFPalette
    let onOpenDrawer: () -> Void
    let onTapMode: () -> Void
    let onTapStatus: () -> Void
    var onTapFullscreen: (() -> Void)? = nil

    private var statusDisplayLabel: String {
        switch lifecycleState {
        case .idle: return "Car off"
        case .scanning: return "Scanning"
        case .connecting: return "Connecting"
        case .connected(let name): return name
        case .recording(_, let kind): return kind == .simulator ? "Simulator" : "Live"
        case .interrupted: return "Interrupted"
        case .replaying: return "Replay"
        case .error: return "Error"
        }
    }

    private var statusDotColor: Color {
        switch lifecycleState {
        case .connected, .recording: return palette.success
        case .scanning, .connecting, .replaying: return palette.warning
        case .interrupted, .error: return palette.danger
        case .idle: return palette.ink3
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: {
                AldrinHaptics.tap()
                onOpenDrawer()
            }) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .frame(width: 38, height: 38)
                    .background(controlBackground(capsule: palette.driveMode != .n))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open navigation menu")

            if elantraNBranding {
                PulseNMonogram(
                    accentColor: driveMode.dotColor(isDark: palette.isDark),
                    isDark: palette.isDark
                )
            }

            if let title, !title.isEmpty {
                Text(title)
                    .font(DCFTypography.urbanist(18, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 4)

            Button(action: {
                AldrinHaptics.tap()
                onTapMode()
            }) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(driveMode.dotColor(isDark: palette.isDark))
                        .frame(width: 8, height: 8)
                    Text(driveMode.rawValue)
                        .font(DCFTypography.urbanist(11, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(controlBackground(capsule: palette.driveMode != .n))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Drive mode \(driveMode.rawValue)")

            Button(action: {
                AldrinHaptics.tap()
                onTapStatus()
            }) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(statusDisplayLabel)
                        .font(DCFTypography.urbanist(11.5, weight: .regular))
                        .foregroundStyle(palette.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(controlBackground(capsule: palette.driveMode != .n))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Connection status \(statusDisplayLabel)")

            if let onTapFullscreen {
                Button(action: {
                    AldrinHaptics.tap()
                    onTapFullscreen()
                }) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.ink)
                        .frame(width: 38, height: 38)
                        .background(controlBackground(capsule: palette.driveMode != .n))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Drive view")
            }
        }
    }

    @ViewBuilder
    private func controlBackground(capsule: Bool) -> some View {
        if capsule {
            Capsule()
                .fill(palette.glassFill)
                .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
        } else {
            PulseChamferedRect(corner: 6, notch: 6)
                .fill(palette.glassFill)
                .overlay(PulseChamferedRect(corner: 6, notch: 6).stroke(palette.glassEdge, lineWidth: 0.9))
        }
    }
}

// MARK: - Slide-Out Navigation Drawer (`02-drawer.png`)

struct PulseDrawerOverlay: View {
    @Binding var isPresented: Bool
    @Binding var selectedSection: PulseNavSection
    let lifecycleState: SessionLifecycleState
    let driveMode: PulseDriveMode
    let elantraNBranding: Bool
    let palette: DCFPalette
    let onOpenVehicleStatus: () -> Void
    let onOpenConnection: () -> Void

    private var connectionLabel: String {
        switch lifecycleState {
        case .idle: return "Car off"
        case .scanning: return "Scanning"
        case .connecting(let n): return "Connecting \(n)"
        case .connected(let n): return n
        case .recording(_, let kind): return kind == .simulator ? "Simulator active" : "Connected"
        case .interrupted: return "Interrupted"
        case .replaying: return "Offline replay"
        case .error: return "Connection error"
        }
    }

    var body: some View {
        GeometryReader { geo in
            let drawerWidth = min(304, max(248, geo.size.width * 0.78))
            ZStack(alignment: .leading) {
                if isPresented {
                    Color.black.opacity(0.50)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28)) {
                                isPresented = false
                            }
                        }

                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Text(elantraNBranding ? "ELANTRA" : "PULSEOBD")
                                    .font(DCFTypography.urbanist(20, weight: .light).italic())
                                    .tracking(4)
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                if elantraNBranding {
                                    PulseNMonogram(
                                        accentColor: driveMode.dotColor(isDark: palette.isDark),
                                        isDark: palette.isDark
                                    )
                                }
                                Spacer()
                            }
                            Text("PulseOBD · live monitor")
                                .font(DCFTypography.urbanist(12, weight: .regular))
                                .foregroundStyle(palette.ink2)
                        }
                        .padding(.top, 18)
                        .padding(.horizontal, 20)

                        Button {
                            AldrinHaptics.tap()
                            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)) {
                                isPresented = false
                            }
                            onOpenVehicleStatus()
                        } label: {
                            ElantraNSideArtwork(
                                accentColor: driveMode.dotColor(isDark: palette.isDark),
                                inkColor: palette.ink,
                                showLiveryStripe: elantraNBranding
                            )
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open Vehicle status 3D and Photo view")

                        HStack(spacing: 8) {
                            Button {
                                AldrinHaptics.tap()
                                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)) {
                                    isPresented = false
                                }
                                onOpenConnection()
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(lifecycleState.isLiveOrSimulated ? palette.success : palette.ink3)
                                        .frame(width: 7, height: 7)
                                    Text(connectionLabel)
                                        .font(DCFTypography.urbanist(12, weight: .medium))
                                        .foregroundStyle(palette.ink2)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                AldrinHaptics.tap()
                                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)) {
                                    isPresented = false
                                }
                                onOpenVehicleStatus()
                            } label: {
                                Text("Vehicle status ›")
                                    .font(DCFTypography.urbanist(11, weight: .medium))
                                    .foregroundStyle(palette.ink3)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                drawerSectionLabel("LIVE")
                                ForEach(PulseNavSection.liveItems) { item in
                                    drawerRow(item)
                                }

                                drawerSectionLabel("SETUP")
                                    .padding(.top, 14)
                                ForEach(PulseNavSection.setupItems) { item in
                                    drawerRow(item)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 24)
                        }
                    }
                    .frame(width: drawerWidth)
                    .frame(maxHeight: .infinity)
                    .background(
                        (palette.isDark ? Color(dcfString: "#0d1213") : Color(dcfString: "#ffffff"))
                            .ignoresSafeArea()
                    )
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 24,
                            topTrailingRadius: 24
                        )
                    )
                    .shadow(color: .black.opacity(0.35), radius: 24, x: 6, y: 0)
                    .transition(.move(edge: .leading))
                }
            }
        }
    }

    private func drawerSectionLabel(_ text: String) -> some View {
        Text(text)
            .font(DCFTypography.urbanist(11, weight: .medium))
            .tracking(1.6)
            .foregroundStyle(palette.ink3)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
    }

    private func drawerRow(_ item: PulseNavSection) -> some View {
        let active = (selectedSection == item)
        let accent = driveMode.dotColor(isDark: palette.isDark)
        return Button {
            AldrinHaptics.tap()
            selectedSection = item
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.25)) {
                isPresented = false
            }
        } label: {
            HStack(spacing: 14) {
                if active {
                    Capsule()
                        .fill(accent)
                        .frame(width: 3, height: 18)
                } else {
                    Color.clear.frame(width: 3, height: 18)
                }

                Image(systemName: item.systemImage)
                    .font(.system(size: 16, weight: active ? .medium : .regular))
                    .foregroundStyle(active ? palette.ink : palette.ink2)
                    .frame(width: 22)

                Text(item.rawValue)
                    .font(DCFTypography.urbanist(15, weight: active ? .medium : .regular))
                    .foregroundStyle(active ? palette.ink : palette.ink2)

                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 46)
            .background(
                Group {
                    if active {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                    }
                }
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Drive Mode Picker Bottom Sheet (`dashboard-modechip-sheet.png`)

struct PulseDriveModePickerSheet: View {
    @EnvironmentObject private var session: SessionManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    private let fallbackPalette: DCFPalette

    init(palette: DCFPalette) {
        self.fallbackPalette = palette
    }

    private var palette: DCFPalette {
        DCFPalette.palette(
            for: session.config.theme.appearanceMode,
            signalChoice: session.config.theme.activeSignal,
            driveMode: session.config.theme.activeDriveMode,
            glassBlur: session.config.theme.isGlassBlurEnabled,
            systemColorScheme: systemColorScheme
        )
    }

    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule()
                .fill(palette.line)
                .frame(width: 36, height: 4)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 4) {
                Text("Drive mode")
                    .font(DCFTypography.urbanist(22, weight: .regular))
                    .foregroundStyle(palette.ink)
                Text("Changes the whole look — backdrop, glass, gauges and motion.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)
            }

            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(PulseDriveMode.allCases) { mode in
                    let isSelected = session.config.theme.activeDriveMode == mode
                    let titleColor: Color = palette.isDark ? .white : Color(dcfString: "#111214")
                    Button {
                        AldrinHaptics.tap()
                        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.3)) {
                            session.config.theme.driveMode = mode
                            session.config.theme.signal = mode.defaultSignal
                        }
                        dismiss()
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
                                            .fill(palette.ink)
                                            .frame(width: 8, height: 8)
                                    }
                                }
                                Spacer()
                                if mode == .n && session.config.theme.isElantraNBrandingEnabled {
                                    PulseNMonogram(accentColor: mode.dotColor(isDark: palette.isDark), isDark: palette.isDark)
                                } else {
                                    Text(mode.rawValue)
                                        .font(DCFTypography.urbanist(14, weight: .semibold))
                                        .tracking(1.6)
                                        .foregroundStyle(titleColor)
                                }
                                Text(mode.subtitle)
                                    .font(DCFTypography.urbanist(11, weight: .regular))
                                    .foregroundStyle(titleColor.opacity(0.75))
                                    .lineLimit(1)
                            }
                            .padding(12)
                        }
                        .frame(height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isSelected ? palette.ink : palette.line, lineWidth: isSelected ? 1.8 : 0.9)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surface.ignoresSafeArea())
        .presentationDetents([.height(340)])
    }
}

// MARK: - Responsive Multi-Line Flow Layout for Chips & Pills

struct PulseFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var widest: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0 && rowWidth + horizontalSpacing + size.width > maxWidth {
                widest = max(widest, rowWidth)
                totalHeight += rowHeight + verticalSpacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = rowWidth == 0 ? size.width : rowWidth + horizontalSpacing + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        widest = max(widest, rowWidth)
        totalHeight += rowHeight
        return CGSize(width: proposal.width ?? widest, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX + 0.5 {
                x = bounds.minX
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
