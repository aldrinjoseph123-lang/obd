import SwiftUI

struct ConnectionSheetView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showAllBLE = false

    private var visibleAdapters: [DiscoveredBLEAdapter] {
        if showAllBLE { return store.ble.discoveredAdapters }
        let likely = store.ble.discoveredAdapters.filter(\.isLikelyOBD)
        return likely.isEmpty ? store.ble.discoveredAdapters : likely
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.ble.connectionState.label)
                                .font(.urbanist(15, weight: .bold))
                            if !store.ble.protocolName.isEmpty {
                                Text(store.ble.protocolName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if store.ble.connectionState.isConnectedOrDemo {
                            Button("Disconnect", role: .destructive) {
                                store.disconnect()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Text("Plug your BLE scanner into the OBD port, switch the ignition on, then tap Scan. It usually appears as \"OBDII\", \"IOS-Vlink\", \"vLinker\", or \"Veepeak\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Status")
                }

                Section {
                    Button {
                        if case .scanning = store.ble.connectionState {
                            store.ble.stopScan()
                        } else {
                            store.ble.startScan()
                        }
                    } label: {
                        Label(
                            store.ble.connectionState == .scanning ? "Stop scanning" : "Scan for BLE adapters",
                            systemImage: "dot.radiowaves.left.and.right"
                        )
                    }

                    Button {
                        store.startDemo()
                        dismiss()
                    } label: {
                        Label("Start Simulated Elantra N Demo", systemImage: "play.circle.fill")
                    }

                    Toggle("Show all nearby BLE devices", isOn: $showAllBLE)
                } header: {
                    Text("Actions")
                }

                Section("Discovered BLE Devices") {
                    if visibleAdapters.isEmpty {
                        Text(store.ble.connectionState == .scanning ? "Scanning…" : "No adapters found yet. Tap Scan above.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(visibleAdapters) { adapter in
                            Button {
                                Task {
                                    await store.connect(to: adapter)
                                    if store.ble.connectionState.isConnectedOrDemo {
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(adapter.name)
                                                .font(.urbanist(15, weight: .bold))
                                            if adapter.isLikelyOBD {
                                                Text("OBD")
                                                    .font(.caption2.bold())
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.cyan.opacity(0.22), in: Capsule())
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

                Section("Connection Log") {
                    if store.ble.connectionLogs.isEmpty {
                        Text("No log entries yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.ble.connectionLogs.suffix(30).reversed(), id: \.self) { line in
                            Text(line)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Connection")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
