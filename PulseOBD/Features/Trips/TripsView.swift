import SwiftUI

struct TripsView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController

    var body: some View {
        NavigationStack {
            List {
                Section("Last Recorded Trip") {
                    if let last = tripRepository.lastSuccessfulTrip {
                        lastTripHeroCard(last)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No trips recorded yet")
                                .font(.headline)
                            Text("Connect to an OBD adapter or start the Elantra N Simulator from the Dashboard to create a local diagnostic trip record.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    Section("Last Connection Attempt") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(attempt.adapterName)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                DiagnosticBadge(
                                    title: attempt.outcome,
                                    color: attempt.outcome.localizedCaseInsensitiveContains("Fail") ? .red : .green
                                )
                            }
                            Text(attempt.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let lastMsg = attempt.entries.last {
                                Text(lastMsg.message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            NavigationLink("Inspect Connection Log (\(attempt.entries.count) events)") {
                                ConnectionAttemptDetailView(attempt: attempt)
                            }
                            .font(.subheadline)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("All Trips (\(tripRepository.trips.count))") {
                    if tripRepository.trips.isEmpty {
                        Text("Recorded trips appear here with raw capture + SQLite telemetry.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(tripRepository.trips) { trip in
                            NavigationLink {
                                TripDetailAndReplayView(
                                    manifest: trip,
                                    tripRepository: tripRepository,
                                    replayController: replayController
                                )
                                .environmentObject(session)
                            } label: {
                                tripRow(trip)
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    tripRepository.togglePin(tripId: trip.tripId)
                                } label: {
                                    Label(trip.pinned ? "Unpin" : "Pin", systemImage: trip.pinned ? "pin.slash" : "pin")
                                }
                                .tint(.orange)
                            }
                            .swipeActions(edge: .trailing) {
                                if trip.tripId != tripRepository.lastSuccessfulTrip?.tripId {
                                    Button(role: .destructive) {
                                        tripRepository.deleteTrip(tripId: trip.tripId)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Trips & Diagnostics")
            .refreshable {
                await tripRepository.recoverAndReload()
            }
        }
    }

    private func lastTripHeroCard(_ trip: TripManifest) -> some View {
        let integrity = tripRepository.loadIntegrity(for: trip.tripId)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.headline)
                    Text("\(trip.adapterName) · \(trip.vehicleName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                DiagnosticBadge(
                    title: integrity?.isValid == true ? "Verified" : trip.status.rawValue.capitalized,
                    color: integrity?.isValid == true ? .green : .orange
                )
            }

            HStack(spacing: 16) {
                metricCell(title: "Duration", value: formatDuration(trip.durationSec))
                metricCell(title: "PIDs", value: "\(trip.recordedPIDIds.count)")
                metricCell(title: "Samples", value: "\(trip.sampleCount)")
                metricCell(title: "Events", value: "\(trip.diagnosticEventCount)")
            }

            HStack(spacing: 10) {
                NavigationLink {
                    TripDetailAndReplayView(
                        manifest: trip,
                        tripRepository: tripRepository,
                        replayController: replayController
                    )
                    .environmentObject(session)
                } label: {
                    Label("Diagnostics & Replay", systemImage: "waveform.path.ecg")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
        }
    }

    private func tripRow(_ trip: TripManifest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if trip.pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                DiagnosticBadge(
                    title: trip.status.rawValue.capitalized,
                    color: trip.status == .completed ? .green : (trip.status == .interrupted ? .orange : .blue)
                )
            }
            Text("\(formatDuration(trip.durationSec)) · \(trip.sampleCount) samples · \(trip.exchangeCount) cmds · \(trip.diagnosticEventCount) diag")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func formatDuration(_ sec: TimeInterval) -> String {
        let total = Int(sec.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}

private struct ConnectionAttemptDetailView: View {
    let attempt: ConnectionAttemptRecord

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent("Adapter", value: attempt.adapterName)
                LabeledContent("Outcome", value: attempt.outcome)
                LabeledContent("Started", value: attempt.startedAt.formatted(date: .abbreviated, time: .standard))
            }
            Section("Events (\(attempt.entries.count))") {
                ForEach(attempt.entries) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(entry.level.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(entry.level == "error" ? .red : (entry.level == "warning" ? .orange : .secondary))
                            Spacer()
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.message)
                            .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Connection Attempt")
    }
}
