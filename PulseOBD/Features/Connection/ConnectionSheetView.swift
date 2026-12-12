import SwiftUI

struct ConnectionSheetView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var bleManager: LiveBLEManager
    @ObservedObject var tripRepository: TripRepository
    private let fallbackPalette: DCFPalette
    var isEmbedded: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var showAllBLE = false

    init(bleManager: LiveBLEManager, tripRepository: TripRepository, palette: DCFPalette, isEmbedded: Bool = false) {
        self.bleManager = bleManager
        self.tripRepository = tripRepository
        self.fallbackPalette = palette
        self.isEmbedded = isEmbedded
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

    private var visibleAdapters: [DiscoveredAdapter] {
        if showAllBLE { return bleManager.discoveredAdapters }
        let likely = bleManager.discoveredAdapters.filter(\.isLikelyOBD)
        return likely.isEmpty ? bleManager.discoveredAdapters : likely
    }

    private var headlineStatus: String {
        switch session.lifecycleState {
        case .idle: return "Car off"
        case .scanning: return "Scanning…"
        case .connecting(let n): return "Connecting · \(n)"
        case .connected(let n): return "Connected · \(n)"
        case .recording(_, let kind): return kind == .simulator ? "Simulator active" : "Live recording"
        case .interrupted: return "Interrupted"
        case .replaying: return "Offline replay"
        case .error: return "Connection error"
        }
    }

    private var chipStatus: String {
        switch session.lifecycleState {
        case .idle: return "Asleep"
        case .scanning: return "Scanning"
        case .connecting: return "Linking"
        case .connected, .recording: return "Live"
        case .replaying: return "Replay"
        case .interrupted, .error: return "Attention"
        }
    }

    var body: some View {
        if isEmbedded {
            mainScrollContent
        } else {
            NavigationStack {
                mainScrollContent
                    .background(
                        PulseModeBackdrop(
                            mode: session.config.theme.activeDriveMode,
                            isDark: palette.isDark,
                            elantraNBranding: session.config.theme.isElantraNBrandingEnabled
                        )
                    )
                    .tint(palette.ink)
                    .navigationTitle("Connection")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { dismiss() }
                                .foregroundStyle(palette.ink)
                        }
                    }
            }
        }
    }

    private var mainScrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(headlineStatus)
                            .font(DCFTypography.urbanist(30, weight: .light))
                            .foregroundStyle(palette.ink)
                        Text("The adapter sleeps when the ignition is off. PulseOBD reconnects when you open it with ignition on or tap Reconnect / Simulate.")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(session.lifecycleState.isLiveOrSimulated ? palette.success : palette.ink3)
                            .frame(width: 7, height: 7)
                        Text(chipStatus)
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Capsule().fill(palette.glassFill))
                    .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
                }

                // Side-by-side primary Reconnect/Simulate + Disconnect pills
                HStack(spacing: 10) {
                    Button {
                        AldrinHaptics.tap()
                        if session.lifecycleState == .scanning {
                            session.stopScan()
                        } else {
                            session.startScan()
                        }
                    } label: {
                        Text(session.lifecycleState == .scanning ? "Stop scan" : "Reconnect OBDII")
                            .font(DCFTypography.buttonLabel)
                            .foregroundStyle(palette.onAction)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.action))
                    }
                    .buttonStyle(.plain)

                    if session.lifecycleState.isLiveOrSimulated {
                        Button {
                            AldrinHaptics.tap()
                            Task { await session.disconnect() }
                        } label: {
                            Text("Disconnect")
                                .font(DCFTypography.urbanist(15, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                                .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            AldrinHaptics.tap()
                            Task {
                                await session.startSimulator()
                                if !isEmbedded { dismiss() }
                            }
                        } label: {
                            Text("Simulate drive")
                                .font(DCFTypography.urbanist(15, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                                .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("BLUETOOTH LE ADAPTERS (YOUR WIRELESS 5.2 SCANNER)")
                    .font(DCFTypography.urbanist(11, weight: .medium))
                    .tracking(1.3)
                    .foregroundStyle(palette.ink3)
                    .padding(.top, 4)

                Text("Plug the scanner into the OBD port, switch the ignition on, then scan. It usually appears as \"OBDII\", \"IOS-Vlink\", \"vLinker\" or similar. Do not pair it in iOS Bluetooth settings.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)

                Button {
                    AldrinHaptics.tap()
                    if session.lifecycleState == .scanning {
                        session.stopScan()
                    } else {
                        session.startScan()
                    }
                } label: {
                    HStack(spacing: 8) {
                        AldrinScanRadar(isScanning: session.lifecycleState == .scanning, palette: palette)
                            .scaleEffect(0.42)
                            .frame(width: 24, height: 24)
                        Text(session.lifecycleState == .scanning ? "Scanning for adapters…" : "Scan for adapters")
                            .font(DCFTypography.urbanist(15, weight: .medium))
                            .foregroundStyle(palette.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.glassFill))
                    .overlay(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).stroke(palette.glassEdge, lineWidth: 0.9))
                }
                .buttonStyle(.plain)

                PulseGlassCard(palette: palette, cornerRadius: 16, padding: 14) {
                    Toggle("Show all nearby BLE devices", isOn: $showAllBLE)
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink)
                        .tint(palette.action)
                }

                Text("DISCOVERED ADAPTERS")
                    .font(DCFTypography.urbanist(11, weight: .medium))
                    .tracking(1.3)
                    .foregroundStyle(palette.ink3)

                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 0) {
                    if visibleAdapters.isEmpty {
                        Text(session.lifecycleState == .scanning ? "Listening for BLE advertisements…" : "Tap Scan for adapters or Simulate drive above.")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                            .padding(16)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(visibleAdapters.enumerated()), id: \.element.id) { idx, adapter in
                                Button {
                                    AldrinHaptics.tap()
                                    Task {
                                        await session.connectBLE(to: adapter)
                                        if !isEmbedded && session.lifecycleState.isLiveOrSimulated {
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "wave.3.right")
                                            .font(.system(size: 16))
                                            .foregroundStyle(adapter.isLikelyOBD ? palette.accent : palette.ink2)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(adapter.name)
                                                .font(DCFTypography.urbanist(15, weight: .regular))
                                                .foregroundStyle(palette.ink)
                                            Text("\(adapter.id.uuidString) · \(adapter.rssi) dBm")
                                                .font(DCFTypography.monoCaption)
                                                .foregroundStyle(palette.ink3)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text("Connect ›")
                                            .font(DCFTypography.appBody)
                                            .foregroundStyle(palette.ink2)
                                    }
                                    .padding(16)
                                }
                                .buttonStyle(.plain)

                                if idx < visibleAdapters.count - 1 {
                                    Rectangle().fill(palette.line).frame(height: 1).padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    Text("CONNECTION ATTEMPT LOG")
                        .font(DCFTypography.urbanist(11, weight: .medium))
                        .tracking(1.3)
                        .foregroundStyle(palette.ink3)

                    PulseGlassCard(palette: palette, cornerRadius: 18, padding: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(attempt.entries.suffix(12).reversed()) { entry in
                                Text("[\(entry.level.capitalized)] \(entry.message)")
                                    .font(DCFTypography.monoCaption)
                                    .foregroundStyle(entry.level == "error" ? palette.danger : palette.ink2)
                            }
                        }
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }
}
