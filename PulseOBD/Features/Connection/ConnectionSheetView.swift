import SwiftUI

struct ConnectionSheetView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var bleManager: LiveBLEManager
    @ObservedObject var tripRepository: TripRepository
    let palette: DCFPalette

    @Environment(\.dismiss) private var dismiss
    @State private var showAllBLE = false

    private var visibleAdapters: [DiscoveredAdapter] {
        if showAllBLE { return bleManager.discoveredAdapters }
        let likely = bleManager.discoveredAdapters.filter(\.isLikelyOBD)
        return likely.isEmpty ? bleManager.discoveredAdapters : likely
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    AldrinPlate(palette: palette) {
                        HStack(spacing: DCFSpacing.md) {
                            AldrinScanRadar(
                                isScanning: session.lifecycleState == .scanning,
                                palette: palette
                            )

                            VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                                Text(session.lifecycleState.shortLabel)
                                    .font(DCFTypography.cardTitle)
                                    .foregroundStyle(palette.ink)
                                Text("Plug your BLE scanner into the OBD-II port and switch ignition on.")
                                    .font(DCFTypography.appBody)
                                    .foregroundStyle(palette.ink2)
                            }
                        }

                        if session.lifecycleState.isLiveOrSimulated {
                            Button("Disconnect") {
                                AldrinHaptics.tap()
                                Task { await session.disconnect() }
                            }
                            .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                            .padding(.top, DCFSpacing.xs)
                        }
                    }

                    HStack(spacing: DCFSpacing.sm) {
                        Button(session.lifecycleState == .scanning ? "Stop scan" : "Scan adapters") {
                            AldrinHaptics.tap()
                            if case .scanning = session.lifecycleState {
                                session.stopScan()
                            } else {
                                session.startScan()
                            }
                        }
                        .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))

                        Button("Simulate") {
                            AldrinHaptics.tap()
                            Task {
                                await session.startSimulator()
                                dismiss()
                            }
                        }
                        .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                    }

                    AldrinPlate(palette: palette, padding: DCFSpacing.md) {
                        Toggle("Show all nearby BLE devices", isOn: $showAllBLE)
                            .font(DCFTypography.appBody)
                    }

                    VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                        Text("Discovered adapters")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)

                        if visibleAdapters.isEmpty {
                            AldrinPlate(palette: palette) {
                                Text(session.lifecycleState == .scanning ? "Listening for BLE advertisements." : "Tap Scan adapters or Simulate above.")
                                    .font(DCFTypography.appBody)
                                    .foregroundStyle(palette.ink2)
                            }
                        } else {
                            AldrinTray(palette: palette) {
                                ForEach(visibleAdapters) { adapter in
                                    Button {
                                        AldrinHaptics.tap()
                                        Task {
                                            await session.connectBLE(to: adapter)
                                            if session.lifecycleState.isLiveOrSimulated {
                                                dismiss()
                                            }
                                        }
                                    } label: {
                                        AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    HStack(spacing: DCFSpacing.xs) {
                                                        Text(adapter.name)
                                                            .font(DCFTypography.cardTitle)
                                                            .foregroundStyle(palette.ink)
                                                        if adapter.isLikelyOBD {
                                                            DiagnosticBadge(
                                                                title: "OBD",
                                                                icon: "checkmark.circle",
                                                                color: palette.signalMark,
                                                                foregroundColor: palette.ink
                                                            )
                                                        }
                                                    }
                                                    Text(adapter.id.uuidString)
                                                        .font(DCFTypography.monoCaption)
                                                        .foregroundStyle(palette.ink3)
                                                }
                                                Spacer()
                                                Text("\(adapter.rssi) dBm")
                                                    .font(DCFTypography.label)
                                                    .monospacedDigit()
                                                    .foregroundStyle(palette.ink2)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if let attempt = tripRepository.lastConnectionAttempt {
                        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                            Text("Connection attempt log")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)

                            AldrinTray(palette: palette) {
                                ForEach(attempt.entries.suffix(20).reversed()) { entry in
                                    AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.sm) {
                                        Text("[\(entry.level.capitalized)] \(entry.message)")
                                            .font(DCFTypography.monoCaption)
                                            .foregroundStyle(entry.level == "error" ? palette.danger : palette.ink2)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.vertical, DCFSpacing.sm)
            }
            .background(palette.bg.ignoresSafeArea())
            .tint(palette.ink)
            .navigationTitle("Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
