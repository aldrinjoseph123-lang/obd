import SwiftUI

struct TripsAndAlertsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedSegment = 0
    @State private var showAddAlert = false
    @State private var showClearDTCConfirm = false

    private var theme: DriveTheme { store.config.theme.driveTheme }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedSegment) {
                    Text("Alerts").tag(0)
                    Text("Trips").tag(1)
                    Text("Faults (DTC)").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedSegment == 0 {
                    alertsList
                } else if selectedSegment == 1 {
                    tripsList
                } else {
                    dtcList
                }
            }
            .navigationTitle("Telemetry & Alerts")
            .toolbar {
                if selectedSegment == 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showAddAlert = true } label: { Image(systemName: "plus") }
                    }
                }
            }
            .sheet(isPresented: $showAddAlert) {
                AddAlertSheet { rule in
                    store.config.alerts.append(rule)
                }
                .environmentObject(store)
            }
            .confirmationDialog("Clear all stored fault codes (Mode 04)?", isPresented: $showClearDTCConfirm, titleVisibility: .visible) {
                Button("Clear DTCs", role: .destructive) {
                    Task { await store.clearDTCs() }
                }
            }
        }
    }

    private var alertsList: some View {
        List {
            Section {
                Text("Alerts watch sensors whenever connected and trigger haptic / audio feedback when a limit is crossed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if store.config.alerts.isEmpty {
                Text("No alerts configured")
                    .foregroundStyle(.secondary)
            } else {
                ForEach($store.config.alerts) { $rule in
                    let sensorName = store.sensor(for: rule.sensorId)?.name ?? rule.sensorId
                    let unit = store.sensor(for: rule.sensorId)?.displayUnit(store.config.unitSystem) ?? ""
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(sensorName, isOn: $rule.enabled)
                            .font(.urbanist(15, weight: .bold))
                        HStack(spacing: 14) {
                            if let hi = rule.limitHigh {
                                Text("High ≥ \(String(format: "%.1f", hi)) \(unit)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            if let lo = rule.limitLow {
                                Text("Low ≤ \(String(format: "%.1f", lo)) \(unit)")
                                    .font(.caption)
                                    .foregroundStyle(.cyan)
                            }
                            Spacer()
                            Toggle("Haptic", isOn: $rule.vibrate).labelsHidden()
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    store.config.alerts.remove(atOffsets: offsets)
                }
            }
        }
    }

    private var tripsList: some View {
        List {
            if store.trips.isEmpty {
                Section {
                    Text("Trips are recorded automatically while connected or in Demo mode and saved when you disconnect (up to 10 trips can be pinned).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(store.trips) { trip in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.urbanist(15, weight: .bold))
                            Spacer()
                            Button {
                                store.togglePinTrip(trip)
                            } label: {
                                Image(systemName: trip.pinned ? "pin.fill" : "pin")
                                    .foregroundStyle(trip.pinned ? theme.secondaryAccent : .secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        let dist = store.config.unitSystem == .us ? trip.distanceKm * 0.621371 : trip.distanceKm
                        let distUnit = store.config.unitSystem == .us ? "mi" : "km"
                        let maxSpd = store.config.unitSystem == .us ? trip.maxSpeedKmh * 0.621371 : trip.maxSpeedKmh
                        let spdUnit = store.config.unitSystem == .us ? "mph" : "km/h"

                        Text(String(format: "Duration %d min · %.1f %@ · Max %.0f %@ · Peak %.0f rpm",
                                    max(1, Int(trip.durationSec / 60)), dist, distUnit, maxSpd, spdUnit, trip.maxRpm))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    for idx in offsets {
                        store.deleteTrip(store.trips[idx])
                    }
                }
            }
        }
    }

    private var dtcList: some View {
        List {
            Section {
                HStack {
                    Button {
                        Task { await store.scanDTCs() }
                    } label: {
                        Label(store.isScanningDTCs ? "Scanning…" : "Scan fault codes", systemImage: "stethoscope")
                    }
                    .disabled(!store.ble.connectionState.isConnectedOrDemo || store.isScanningDTCs)

                    Spacer()

                    Button("Clear", role: .destructive) {
                        showClearDTCConfirm = true
                    }
                    .disabled(store.dtcs.isEmpty || !store.ble.connectionState.isConnectedOrDemo)
                }
            }

            if store.dtcs.isEmpty {
                Section("Codes") {
                    Text(store.ble.connectionState.isConnectedOrDemo ? "No fault codes found." : "Connect to scan for OBD-II trouble codes (Mode 03 / 07).")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Detected Codes") {
                    ForEach(store.dtcs) { dtc in
                        HStack {
                            Text(dtc.code)
                                .font(.system(.headline, design: .monospaced))
                                .foregroundStyle(dtc.isPending ? .orange : .red)
                            VStack(alignment: .leading) {
                                Text(dtc.isPending ? "Pending" : "Confirmed")
                                    .font(.caption.bold())
                                Text(dtc.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct AddAlertSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var sensorId = "01:05"
    @State private var highText = "112"
    @State private var lowText = ""
    @State private var vibrate = true
    @State private var sound = true
    var onAdd: (AlertRule) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sensor", selection: $sensorId) {
                    ForEach(store.allSensors) { s in
                        Text(s.name).tag(s.id)
                    }
                }
                TextField("High limit (optional, metric base)", text: $highText)
                    .keyboardType(.decimalPad)
                TextField("Low limit (optional, metric base)", text: $lowText)
                    .keyboardType(.decimalPad)
                Toggle("Vibrate / Haptic", isOn: $vibrate)
                Toggle("Alert tone", isOn: $sound)
            }
            .navigationTitle("New Alert Rule")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onAdd(AlertRule(
                            sensorId: sensorId,
                            enabled: true,
                            limitHigh: Double(highText),
                            limitLow: Double(lowText),
                            vibrate: vibrate,
                            sound: sound
                        ))
                        dismiss()
                    }
                }
            }
        }
    }
}
