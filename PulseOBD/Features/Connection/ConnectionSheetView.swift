import SwiftUI

struct ConnectionSheetView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var bleManager: LiveBLEManager
    @ObservedObject var tripRepository: TripRepository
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
                Section("Session Status") {
                    HStack {
                        Text(session.lifecycleState.shortLabel)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if session.lifecycleState.isLiveOrSimulated {
                            Button("Disconnect", role: .destructive) {
                                Task { await session.disconnect() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Text("Plug your BLE ELM327 scanner (vLinker, IOS-Vlink, OBDII) into the OBD-II port and turn ignition on before scanning.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Connect") {
                    Button {
                        if case .scanning = session.lifecycleState {
                            session.stopScan()
                        } else {
                            session.startScan()
                        }
                    } label: {
                        Label(
                            session.lifecycleState == .scanning ? "Stop scanning" : "Scan for BLE adapters",
                            systemImage: "dot.radiowaves.left.and.right"
                        )
                    }

                    Button {
                        Task {
                            await session.startSimulator()
                            dismiss()
                        }
                    } label: {
                        Label("Start Elantra N Simulator (ISO 15765-4)", systemImage: "play.circle.fill")
                    }

                    Toggle("Show all nearby BLE devices", isOn: $showAllBLE)
                }

                Section("Discovered BLE Devices") {
                    if visibleAdapters.isEmpty {
                        Text(session.lifecycleState == .scanning ? "Scanning…" : "No BLE adapters discovered yet.")
                            .foregroundStyle(.secondary)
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
                                        HStack(spacing: 6) {
                                            Text(adapter.name).font(.subheadline.weight(.semibold))
                                            if adapter.isLikelyOBD {
                                                DiagnosticBadge(title: "OBD", color: .cyan)
                                            }
                                        }
                                        Text(adapter.id.uuidString)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(adapter.rssi) dBm")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    Section("Connection Attempt Log") {
                        ForEach(attempt.entries.suffix(25).reversed()) { entry in
                            Text("[\(entry.level.uppercased())] \(entry.message)")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(entry.level == "error" ? .red : .secondary)
                        }
                    }
                }
            }
            .navigationTitle("OBD Connection")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }
}
