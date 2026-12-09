import SwiftUI

struct TripsView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette

    var body: some View {
        NavigationStack {
            List {
                Section {
                    AldrinHeaderBand(
                        lightLead: "Recorded",
                        heavyFocus: "trips",
                        contextDim: "\(tripRepository.trips.count) session(s) archived,",
                        contextBright: "offline replay ready",
                        palette: palette
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section("Last recorded trip") {
                    if let last = tripRepository.lastSuccessfulTrip {
                        lastTripHeroCard(last)
                    } else {
                        DCFEmptyCard(
                            title: "No recorded trips yet",
                            message: "Start a live adapter session or simulator session from the Dashboard to create a local diagnostic trip.",
                            actionTitle: "Start simulator",
                            palette: palette
                        ) {
                            Task { await session.startSimulator() }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    Section("Last connection attempt") {
                        let isFailed = attempt.outcome.localizedCaseInsensitiveContains("Fail")
                        VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                            HStack {
                                Text(attempt.adapterName)
                                    .font(DCFTypography.cardTitle)
                                    .foregroundStyle(palette.ink)
                                Spacer()
                                DiagnosticBadge(
                                    title: attempt.outcome,
                                    icon: isFailed ? "xmark.circle" : "checkmark.circle",
                                    color: isFailed ? palette.danger : palette.success
                                )
                            }
                            Text(attempt.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                            if let lastMsg = attempt.entries.last {
                                Text(lastMsg.message)
                                    .font(DCFTypography.body)
                                    .foregroundStyle(palette.ink2)
                                    .lineLimit(2)
                            }
                            NavigationLink("Inspect connection log (\(attempt.entries.count) events)") {
                                ConnectionAttemptDetailView(attempt: attempt, palette: palette)
                            }
                            .font(DCFTypography.body)
                        }
                        .padding(.vertical, DCFSpacing.xxs)
                    }
                }

                Section("All trips (\(tripRepository.trips.count))") {
                    if tripRepository.trips.isEmpty {
                        Text("Recorded trips appear here with raw capture and SQLite telemetry.")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink2)
                    } else {
                        ForEach(tripRepository.trips) { trip in
                            NavigationLink {
                                TripDetailAndReplayView(
                                    manifest: trip,
                                    tripRepository: tripRepository,
                                    replayController: replayController,
                                    palette: palette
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
                                .tint(palette.warning)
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

                Section {
                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(palette.bg)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await tripRepository.recoverAndReload()
            }
        }
    }

    private func lastTripHeroCard(_ trip: TripManifest) -> some View {
        let integrity = tripRepository.loadIntegrity(for: trip.tripId)
        let isVerified = integrity?.isValid == true
        return VStack(alignment: .leading, spacing: DCFSpacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)
                    Text("\(trip.adapterName) · \(trip.vehicleName)")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                }
                Spacer()
                DiagnosticBadge(
                    title: isVerified ? "Verified" : trip.status.rawValue.capitalized,
                    icon: isVerified ? "checkmark.shield" : "exclamationmark.triangle",
                    color: isVerified ? palette.success : palette.warning
                )
            }

            HStack(spacing: DCFSpacing.md) {
                metricCell(title: "Duration", value: formatDuration(trip.durationSec))
                metricCell(title: "Sensors", value: "\(trip.recordedPIDIds.count)")
                metricCell(title: "Samples", value: "\(trip.sampleCount)")
                metricCell(title: "Events", value: "\(trip.diagnosticEventCount)")
            }

            NavigationLink {
                TripDetailAndReplayView(
                    manifest: trip,
                    tripRepository: tripRepository,
                    replayController: replayController,
                    palette: palette
                )
                .environmentObject(session)
            } label: {
                Text("Open diagnostics")
                    .font(DCFTypography.buttonLabel)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(palette.action, in: Capsule())
                    .foregroundStyle(palette.onAction)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, DCFSpacing.xxs)
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink2)
            Text(value)
                .font(DCFTypography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(palette.ink)
        }
    }

    private func tripRow(_ trip: TripManifest) -> some View {
        VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
            HStack {
                if trip.pinned {
                    Image(systemName: "pin")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.warning)
                }
                Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink)
                Spacer()
                DiagnosticBadge(
                    title: trip.status.rawValue.capitalized,
                    icon: trip.status == .completed ? "checkmark.circle" : "exclamationmark.triangle",
                    color: trip.status == .completed ? palette.success : (trip.status == .interrupted ? palette.warning : palette.info)
                )
            }
            Text("\(formatDuration(trip.durationSec)) · \(trip.sampleCount) samples · \(trip.exchangeCount) commands · \(trip.diagnosticEventCount) events")
                .font(DCFTypography.label)
                .monospacedDigit()
                .foregroundStyle(palette.ink2)
        }
        .padding(.vertical, 2)
    }

    private func formatDuration(_ sec: TimeInterval) -> String {
        let total = Int(sec.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct ConnectionAttemptDetailView: View {
    let attempt: ConnectionAttemptRecord
    let palette: DCFPalette

    var body: some View {
        List {
            Section("Summary") {
                LabeledContent("Adapter", value: attempt.adapterName)
                LabeledContent("Outcome", value: attempt.outcome)
                LabeledContent("Started", value: attempt.startedAt.formatted(date: .abbreviated, time: .standard))
            }
            Section("Events (\(attempt.entries.count))") {
                ForEach(attempt.entries) { entry in
                    VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                        HStack {
                            Text(entry.level.capitalized)
                                .font(DCFTypography.labelMedium)
                                .foregroundStyle(entry.level == "error" ? palette.danger : (entry.level == "warning" ? palette.warning : palette.ink2))
                            Spacer()
                            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                .font(DCFTypography.label)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink3)
                        }
                        Text(entry.message)
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.bg)
        .navigationTitle("Connection attempt")
    }
}
