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
            List {
                Section("Status") {
                    HStack {
                        Text(session.lifecycleState.shortLabel)
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Spacer()
                        if session.lifecycleState.isLiveOrSimulated {
                            Button("Disconnect", role: .destructive) {
                                Task { await session.disconnect() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Text("Plug your BLE scanner into the OBD-II port and turn ignition on before scanning.")
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink2)
                }

                Section("Connect") {
                    Button(session.lifecycleState == .scanning ? "Stop scan" : "Scan adapters") {
                        if case .scanning = session.lifecycleState {
                            session.stopScan()
                        } else {
                            session.startScan()
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))

                    Button("Start simulator") {
                        Task {
                            await session.startSimulator()
                            dismiss()
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))

                    Toggle("Show all nearby BLE devices", isOn: $showAllBLE)
                        .font(DCFTypography.body)
                }

                Section("Discovered BLE adapters") {
                    if visibleAdapters.isEmpty {
                        Text(session.lifecycleState == .scanning ? "Scanning for nearby BLE adapters." : "No BLE adapters found yet. Tap Scan adapters above.")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink2)
                    } else {
                        ForEach(visibleAdapters) { adapter in
                            Button {
                                Task {
                                    await session.connectBLE(to: adapter)
                                    if session.lifecycleState.isLiveOrSimulated {
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: DCFSpacing.xs) {
                                            Text(adapter.name)
                                                .font(DCFTypography.cardTitle)
                                                .foregroundStyle(palette.ink)
                                            if adapter.isLikelyOBD {
                                                DiagnosticBadge(title: "OBD", icon: "checkmark.circle", color: palette.info)
                                            }
                                        }
                                        Text(adapter.id.uuidString)
                                            .font(DCFTypography.label)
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
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    Section("Connection attempt log") {
                        ForEach(attempt.entries.suffix(25).reversed()) { entry in
                            Text("[\(entry.level.capitalized)] \(entry.message)")
                                .font(DCFTypography.monoCaption)
                                .foregroundStyle(entry.level == "error" ? palette.danger : palette.ink2)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .navigationTitle("Connection")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
