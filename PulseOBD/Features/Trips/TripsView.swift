import SwiftUI

struct TripsView: View {
    enum TripFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case completed = "Completed"
        case interrupted = "Interrupted"
        case pinned = "Pinned"
        var id: String { rawValue }
    }

    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette

    @State private var filter: TripFilter = .all

    private var filteredTrips: [TripManifest] {
        switch filter {
        case .all: return tripRepository.trips
        case .completed: return tripRepository.trips.filter { $0.status == .completed }
        case .interrupted: return tripRepository.trips.filter { $0.status == .interrupted }
        case .pinned: return tripRepository.trips.filter(\.pinned)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Every drive is summarised automatically: low, average and high for each sensor, and full raw transport capture for offline replay. The last \(session.config.maxStoredTrips) are kept; pin a trip to keep it for good.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)

                if let last = tripRepository.lastSuccessfulTrip {
                    lastTripHeroCard(last)
                } else {
                    PulseGlassCard(palette: palette, cornerRadius: 20, padding: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("No recorded trips yet")
                                .font(DCFTypography.cardTitle)
                                .foregroundStyle(palette.ink)
                            Text("Start a live adapter or simulator session from Connection or Dashboard to record an offline replay bundle.")
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink2)
                            Button {
                                AldrinHaptics.tap()
                                Task { await session.startSimulator() }
                            } label: {
                                Text("Start simulator")
                                    .font(DCFTypography.buttonLabel)
                                    .foregroundStyle(palette.onAction)
                                    .padding(.horizontal, 20)
                                    .frame(height: 44)
                                    .background(Capsule().fill(palette.action))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let attempt = tripRepository.lastConnectionAttempt {
                    lastAttemptCard(attempt)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("RECENT TRIPS")
                        .font(DCFTypography.urbanist(11, weight: .medium))
                        .tracking(1.4)
                        .foregroundStyle(palette.ink3)

                    AldrinSegmentedPills(
                        options: TripFilter.allCases,
                        selection: $filter,
                        label: { $0.rawValue },
                        palette: palette
                    )
                }

                if filteredTrips.isEmpty {
                    PulseGlassCard(palette: palette, cornerRadius: 18, padding: 16) {
                        Text("No trips match the \(filter.rawValue.lowercased()) filter.")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredTrips) { trip in
                            tripGlassCardRow(trip)
                        }
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .refreshable {
            await tripRepository.recoverAndReload()
        }
    }

    private func lastTripHeroCard(_ trip: TripManifest) -> some View {
        let integrity = tripRepository.loadIntegrity(for: trip.tripId)
        let isVerified = integrity?.isValid == true

        return PulseGlassCard(palette: palette, cornerRadius: 20, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last recorded trip")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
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
                        color: isVerified ? palette.success : palette.warning,
                        foregroundColor: palette.ink
                    )
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(formatDuration(trip.durationSec))
                        .font(DCFTypography.urbanist(44, weight: .ultraLight))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                    Text("duration")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                    Spacer()
                }

                HStack(spacing: 18) {
                    metricCell(title: "Sensors", value: "\(trip.recordedPIDIds.count)")
                    metricCell(title: "Samples", value: "\(trip.sampleCount)")
                    metricCell(title: "Events", value: "\(trip.diagnosticEventCount)")
                    metricCell(title: "Rate", value: String(format: "%.0f Hz", trip.averageSamplingHz))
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
                    HStack {
                        Text("Open diagnostics & replay")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 14))
                            .frame(width: 32, height: 32)
                            .background(palette.onAction, in: Circle())
                            .foregroundStyle(palette.action)
                    }
                    .font(DCFTypography.buttonLabel)
                    .padding(.leading, 18)
                    .padding(.trailing, 7)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 999).fill(palette.action))
                    .foregroundStyle(palette.onAction)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func lastAttemptCard(_ attempt: ConnectionAttemptRecord) -> some View {
        let isFailed = attempt.outcome.localizedCaseInsensitiveContains("Fail")
        let isInProgress = attempt.outcome.localizedCaseInsensitiveContains("Scan") || attempt.outcome.localizedCaseInsensitiveContains("In progress")
        let badgeColor = isFailed ? palette.danger : (isInProgress ? palette.warning : palette.success)
        let badgeIcon = isFailed ? "xmark.circle" : (isInProgress ? "dot.radiowaves.left.and.right" : "checkmark.circle")

        return PulseGlassCard(palette: palette, cornerRadius: 18, padding: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Last connection attempt")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                    Spacer()
                    DiagnosticBadge(
                        title: attempt.outcome,
                        icon: badgeIcon,
                        color: badgeColor,
                        foregroundColor: palette.ink
                    )
                }
                Text(attempt.adapterName)
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                if let lastMsg = attempt.entries.last {
                    Text(lastMsg.message)
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                        .lineLimit(2)
                }
                NavigationLink {
                    ConnectionAttemptDetailView(attempt: attempt, palette: palette)
                } label: {
                    HStack(spacing: 6) {
                        Text("Inspect log (\(attempt.entries.count))")
                        Image(systemName: "arrow.up.right").font(.system(size: 11))
                    }
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(palette.surface2, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
    }

    private func tripGlassCardRow(_ trip: TripManifest) -> some View {
        let isLastProtected = (trip.tripId == tripRepository.lastSuccessfulTrip?.tripId)
        return PulseGlassCard(palette: palette, cornerRadius: 18, padding: 16) {
            HStack(spacing: 12) {
                NavigationLink {
                    TripDetailAndReplayView(
                        manifest: trip,
                        tripRepository: tripRepository,
                        replayController: replayController,
                        palette: palette
                    )
                    .environmentObject(session)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(DCFTypography.urbanist(16, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text("\(formatDuration(trip.durationSec)) · \(trip.sampleCount) samples · \(trip.exchangeCount) cmds")
                            .font(DCFTypography.appBody)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
                        if trip.diagnosticEventCount > 0 {
                            Text("\(trip.diagnosticEventCount) diagnostic event(s)")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.danger)
                        } else if trip.status == .interrupted {
                            Text("Interrupted session — recovered")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.warning)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)

                DCFIconButton(
                    systemName: trip.pinned ? "pin.fill" : "pin",
                    accessibilityLabelText: trip.pinned ? "Unpin trip" : "Pin trip",
                    palette: palette,
                    usesActionFill: trip.pinned
                ) {
                    AldrinHaptics.select()
                    tripRepository.togglePin(tripId: trip.tripId)
                }

                if !isLastProtected {
                    DCFIconButton(
                        systemName: "trash",
                        accessibilityLabelText: "Delete trip",
                        palette: palette
                    ) {
                        AldrinHaptics.tap()
                        tripRepository.deleteTrip(tripId: trip.tripId)
                    }
                }
            }
        }
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink2)
            Text(value)
                .font(DCFTypography.rowNumeral)
                .monospacedDigit()
                .foregroundStyle(palette.ink)
        }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PulseGlassCard(palette: palette, cornerRadius: 18, padding: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        row("Adapter", attempt.adapterName)
                        row("Outcome", attempt.outcome)
                        row("Started", attempt.startedAt.formatted(date: .abbreviated, time: .standard))
                    }
                }

                PulseGlassCard(palette: palette, cornerRadius: 18, padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(attempt.entries.enumerated()), id: \.element.id) { idx, entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.level.capitalized)
                                        .font(DCFTypography.label)
                                        .foregroundStyle(entry.level == "error" ? palette.danger : (entry.level == "warning" ? palette.warning : palette.ink2))
                                    Spacer()
                                    Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                        .font(DCFTypography.label)
                                        .monospacedDigit()
                                        .foregroundStyle(palette.ink3)
                                }
                                Text(entry.message)
                                    .font(DCFTypography.appBody)
                                    .foregroundStyle(palette.ink)
                            }
                            .padding(14)

                            if idx < attempt.entries.count - 1 {
                                Rectangle().fill(palette.line).frame(height: 1).padding(.horizontal, 14)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(
            PulseModeBackdrop(
                mode: palette.driveMode,
                isDark: palette.isDark
            )
        )
        .navigationTitle("Connection log")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(DCFTypography.appBody).foregroundStyle(palette.ink2)
            Spacer()
            Text(value).font(DCFTypography.appBody).foregroundStyle(palette.ink)
        }
    }
}
