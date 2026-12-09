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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DCFSpacing.md) {
                    AldrinHeaderBand(
                        lightLead: "Recorded",
                        heavyFocus: "trips",
                        contextDim: "\(tripRepository.trips.count) session(s) archived,",
                        contextBright: "offline replay ready",
                        palette: palette
                    )

                    if let last = tripRepository.lastSuccessfulTrip {
                        lastTripHeroCard(last)
                            .aldrinRise()
                    } else {
                        DCFEmptyCard(
                            title: "No recorded trips yet",
                            message: "Start a live adapter or simulator session from Dashboard to create an offline replay capture.",
                            actionTitle: "Start simulator",
                            palette: palette
                        ) {
                            AldrinHaptics.tap()
                            Task { await session.startSimulator() }
                        }
                    }

                    if let attempt = tripRepository.lastConnectionAttempt {
                        lastAttemptCard(attempt)
                    }

                    AldrinSegmentedPills(
                        options: TripFilter.allCases,
                        selection: $filter,
                        label: { $0.rawValue },
                        palette: palette
                    )

                    if filteredTrips.isEmpty {
                        AldrinPlate(palette: palette) {
                            Text("No trips match the \(filter.rawValue.lowercased()) filter.")
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink2)
                        }
                    } else {
                        AldrinTray(palette: palette) {
                            ForEach(filteredTrips) { trip in
                                tripPlateRow(trip)
                            }
                        }
                    }

                    Color.clear
                        .frame(height: DCFSpacing.dockClearance)
                }
                .padding(.horizontal, DCFSpacing.outerMargin)
                .padding(.top, DCFSpacing.sm)
            }
            .background(palette.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await tripRepository.recoverAndReload()
            }
        }
    }

    private func lastTripHeroCard(_ trip: TripManifest) -> some View {
        let integrity = tripRepository.loadIntegrity(for: trip.tripId)
        let isVerified = integrity?.isValid == true

        return AldrinPlate(palette: palette, cornerRadius: DCFRadius.lg, padding: DCFSpacing.cardPad) {
            VStack(alignment: .leading, spacing: DCFSpacing.md) {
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

                HStack(alignment: .firstTextBaseline, spacing: DCFSpacing.xs) {
                    Text(formatDuration(trip.durationSec))
                        .font(DCFTypography.urbanist(48, weight: .ultraLight))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                    Text("duration")
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.ink2)
                    Spacer()
                }

                HStack(spacing: DCFSpacing.lg) {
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
                        Text("Open diagnostics")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 14, weight: .regular))
                            .frame(width: 34, height: 34)
                            .background(palette.onAction, in: Circle())
                            .foregroundStyle(palette.action)
                    }
                    .font(DCFTypography.buttonLabel)
                    .padding(.leading, DCFSpacing.lg)
                    .padding(.trailing, 7)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(palette.action, in: Capsule())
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
        return AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.xs) {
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
                    HStack(spacing: DCFSpacing.xs) {
                        Text("Inspect log (\(attempt.entries.count))")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .regular))
                    }
                    .font(DCFTypography.label)
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, DCFSpacing.md)
                    .frame(minHeight: 36)
                    .background(palette.glassFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
    }

    private func tripPlateRow(_ trip: TripManifest) -> some View {
        let isLastProtected = (trip.tripId == tripRepository.lastSuccessfulTrip?.tripId)
        return AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
            HStack(spacing: DCFSpacing.sm) {
                NavigationLink {
                    TripDetailAndReplayView(
                        manifest: trip,
                        tripRepository: tripRepository,
                        replayController: replayController,
                        palette: palette
                    )
                    .environmentObject(session)
                } label: {
                    VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                        HStack(spacing: DCFSpacing.xs) {
                            Circle()
                                .fill(trip.status == .completed ? palette.success : (trip.status == .interrupted ? palette.warning : palette.info))
                                .frame(width: 7, height: 7)
                            Text(trip.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(DCFTypography.cardTitle)
                                .foregroundStyle(palette.ink)
                        }
                        Text("\(formatDuration(trip.durationSec)) · \(trip.sampleCount) samples · \(trip.exchangeCount) cmds")
                            .font(DCFTypography.label)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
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
            VStack(alignment: .leading, spacing: DCFSpacing.md) {
                AldrinPlate(palette: palette) {
                    VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                        row("Adapter", attempt.adapterName)
                        row("Outcome", attempt.outcome)
                        row("Started", attempt.startedAt.formatted(date: .abbreviated, time: .standard))
                    }
                }

                AldrinTray(palette: palette) {
                    ForEach(attempt.entries) { entry in
                        AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                            VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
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
                        }
                    }
                }

                Color.clear
                    .frame(height: DCFSpacing.dockClearance)
            }
            .padding(.horizontal, DCFSpacing.outerMargin)
            .padding(.vertical, DCFSpacing.sm)
        }
        .background(palette.bg.ignoresSafeArea())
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
