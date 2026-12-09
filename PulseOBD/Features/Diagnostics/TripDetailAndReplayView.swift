import SwiftUI
import UIKit

struct TripDetailAndReplayView: View {
    enum InspectorTab: String, CaseIterable, Identifiable {
        case replay = "Replay"
        case charts = "Series"
        case commands = "Commands"
        case raw = "Capture"
        var id: String { rawValue }
    }

    let manifest: TripManifest
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette

    @State private var activeTab: InspectorTab = .replay
    @State private var rawFrames: [CapturedRawFrame] = []
    @State private var samples: [StoredTelemetrySample] = []
    @State private var exchanges: [StoredProtocolExchange] = []
    @State private var diagnosticEvents: [DiagnosticEventRecord] = []
    @State private var integrity: TripIntegrity?
    @State private var selectedChartSensorId: String = "01:0C"
    @State private var exportURL: URL?
    @State private var envelopeCopyStatus: String?
    @State private var isLoading = true

    private var failureIndices: Set<Int> {
        Set(replayController.steps.enumerated().compactMap { $0.element.hasFailure ? $0.offset : nil })
    }

    var body: some View {
        VStack(spacing: DCFSpacing.sm) {
            AldrinSegmentedPills(
                options: InspectorTab.allCases,
                selection: $activeTab,
                label: { $0.rawValue },
                palette: palette
            )
            .padding(.horizontal, DCFSpacing.outerMargin)
            .padding(.top, DCFSpacing.xs)

            if isLoading {
                Spacer()
                ProgressView("Loading trip capture")
                    .font(DCFTypography.appBody)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: DCFSpacing.md) {
                        switch activeTab {
                        case .replay: replayTab
                        case .charts: chartsTab
                        case .commands: commandsTab
                        case .raw: rawAndDiagnosticsTab
                        }

                        Color.clear
                            .frame(height: DCFSpacing.dockClearance)
                    }
                    .padding(.horizontal, DCFSpacing.outerMargin)
                    .padding(.top, DCFSpacing.xxs)
                }
            }
        }
        .background(palette.bg.ignoresSafeArea())
        .tint(palette.ink)
        .navigationTitle("Trip diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Export diagnostic bundle")
                }
            }
        }
        .task {
            await loadTripData()
        }
    }

    // MARK: - Breakpoint Replay Tab

    @ViewBuilder
    private var replayTab: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                Text("Offline replay pipeline")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                Text("Replays the recorded command stream through the shared parser, formula, and telemetry engine.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)

                if !replayController.steps.isEmpty {
                    AldrinReplayRuler(
                        totalSteps: replayController.steps.count,
                        currentIndex: replayController.currentStepIndex,
                        failureIndices: failureIndices,
                        palette: palette
                    ) { targetIdx in
                        Task { await replayController.seek(to: targetIdx) }
                    }
                }

                HStack(spacing: DCFSpacing.xs) {
                    Button(replayController.isPlaying ? "Pause" : "Play") {
                        AldrinHaptics.tap()
                        if replayController.isPlaying {
                            replayController.pause()
                        } else if replayController.activeTrip?.tripId != manifest.tripId {
                            Task { await session.startOfflineReplay(for: manifest) }
                        } else {
                            replayController.play()
                        }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .primary, palette: palette))

                    DCFIconButton(systemName: "backward.frame", accessibilityLabelText: "Previous step", palette: palette) {
                        AldrinHaptics.tick()
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepPrevious()
                        }
                    }

                    DCFIconButton(systemName: "forward.frame", accessibilityLabelText: "Next step", palette: palette) {
                        AldrinHaptics.tick()
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepNext()
                        }
                    }
                }

                AldrinSegmentedPills(
                    options: ReplaySpeed.allCases,
                    selection: $replayController.speed,
                    label: { $0.label },
                    palette: palette
                )

                Toggle("Pause on response failures", isOn: $replayController.breakOnFailure)
                    .font(DCFTypography.appBody)

                if replayController.totalFailuresCount > 0 {
                    Button("Jump to failure (\(replayController.totalFailuresCount))") {
                        AldrinHaptics.tap()
                        Task { await replayController.jumpToNextFailure() }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                }
            }
        }

        if let reason = replayController.hitBreakpointReason {
            DCFWarningCard(
                isCritical: true,
                cause: "Decoder failure at current frame",
                impact: reason,
                actionTitle: "Step next",
                palette: palette
            ) {
                AldrinHaptics.tick()
                Task { await replayController.stepNext() }
            }
        }

        if let step = replayController.currentStep {
            AldrinPlate(palette: palette) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    HStack {
                        Text("Step \(step.id + 1) of \(replayController.steps.count)")
                            .font(DCFTypography.cardTitle)
                            .foregroundStyle(palette.ink)
                        Spacer()
                        Text(String(format: "%.1f ms", step.exchange.latencyMs))
                            .font(DCFTypography.label)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
                    }

                    keyValueRow("Command", step.exchange.command)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original response (ASCII)")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Text(step.exchange.response.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(DCFSpacing.sm)
                    .background(palette.surface2, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original response (Hex)")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Text(step.rawHex)
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(DCFSpacing.sm)
                    .background(palette.surface2, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))

                    if step.decodedReadings.isEmpty {
                        Text(step.errorMessage ?? "Control or discovery command")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(step.hasFailure ? palette.danger : palette.ink2)
                    } else {
                        ForEach(step.decodedReadings, id: \.sensorId) { r in
                            HStack {
                                Text(session.sensor(for: r.sensorId)?.name ?? r.sensorId)
                                    .font(DCFTypography.appBody)
                                    .foregroundStyle(palette.ink2)
                                Spacer()
                                Text("\(String(format: "%.2f", r.value)) \(r.unit)")
                                    .font(DCFTypography.rowNumeral)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink)
                            }
                        }
                    }
                }
            }
        }

        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                Text("Manifest and integrity")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                keyValueRow("Status", manifest.status.rawValue.capitalized)
                keyValueRow("Firmware", manifest.firmware)
                keyValueRow("Protocol", manifest.protocolName)
                keyValueRow("Average rate", String(format: "%.1f Hz", manifest.averageSamplingHz))
                if let integrity {
                    keyValueRow("Raw capture", "\(integrity.rawFrameCount) frames (\(integrity.rawBytesLength) B)")
                    keyValueRow("Raw SHA-256", String(integrity.rawCaptureSHA256.prefix(16)) + "…")
                }

                Button("Copy Sync Envelope (v2.0)") {
                    AldrinHaptics.tap()
                    Task {
                        if let json = await session.buildEnvelopeJSON(for: manifest) {
                            UIPasteboard.general.string = json
                            envelopeCopyStatus = "Columnar envelope JSON copied to clipboard."
                        } else {
                            envelopeCopyStatus = "Unable to build envelope for this trip."
                        }
                    }
                }
                .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                .padding(.top, DCFSpacing.xxs)

                if let envelopeCopyStatus {
                    Text(envelopeCopyStatus)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.signalMark)
                }
            }
        }
    }

    // MARK: - Telemetry Series Tab

    @ViewBuilder
    private var chartsTab: some View {
        let availableSensorIds = Array(Set(samples.map(\.sensorId))).sorted()
        let filtered = samples.filter { $0.sensorId == selectedChartSensorId }
        let selectedSensor = session.sensor(for: selectedChartSensorId)

        if availableSensorIds.isEmpty {
            AldrinPlate(palette: palette) {
                Text("No decoded telemetry samples recorded in this trip.")
                    .font(DCFTypography.appBody)
                    .foregroundStyle(palette.ink2)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DCFSpacing.xs) {
                    ForEach(availableSensorIds, id: \.self) { sid in
                        let isSelected = sid == selectedChartSensorId
                        Button {
                            AldrinHaptics.select()
                            selectedChartSensorId = sid
                        } label: {
                            Text(session.sensor(for: sid)?.shortLabel ?? sid)
                                .font(DCFTypography.label)
                                .padding(.horizontal, DCFSpacing.md)
                                .frame(minHeight: 38)
                                .background(isSelected ? palette.action : palette.surface, in: Capsule())
                                .foregroundStyle(isSelected ? palette.onAction : palette.ink2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            AldrinPlate(palette: palette) {
                VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                    Text(selectedSensor?.name ?? selectedChartSensorId)
                        .font(DCFTypography.cardTitle)
                        .foregroundStyle(palette.ink)

                    if filtered.count >= 2 {
                        let vals = filtered.map(\.value)
                        let lo = vals.min() ?? 0
                        let hi = max(lo + 0.001, vals.max() ?? 1)
                        let latestVal = vals.last ?? 0
                        let unit = selectedSensor?.unit ?? ""

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(String(format: "%.1f", latestVal))
                                .font(DCFTypography.cardNumeral)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink)
                            Text(unit)
                                .font(DCFTypography.body)
                                .foregroundStyle(palette.ink3)
                            Spacer()
                            Text("\(filtered.count) samples")
                                .font(DCFTypography.label)
                                .foregroundStyle(palette.ink2)
                        }

                        GeometryReader { geo in
                            let maxIdx = vals.enumerated().max(by: { $0.element < $1.element })?.offset ?? (vals.count - 1)
                            ZStack {
                                Path { p in
                                    for (i, v) in vals.enumerated() {
                                        let x = geo.size.width * CGFloat(i) / CGFloat(vals.count - 1)
                                        let norm = (v - lo) / (hi - lo)
                                        let y = geo.size.height * (1 - CGFloat(norm))
                                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(palette.ink, lineWidth: 1.5)

                                let px = geo.size.width * CGFloat(maxIdx) / CGFloat(vals.count - 1)
                                let pnorm = (vals[maxIdx] - lo) / (hi - lo)
                                let py = geo.size.height * (1 - CGFloat(pnorm))
                                Circle()
                                    .fill(palette.signalMark)
                                    .frame(width: 6, height: 6)
                                    .position(x: px, y: py)
                            }
                        }
                        .frame(height: 170)

                        HStack {
                            Text(String(format: "Low %.1f %@", lo, unit))
                            Spacer()
                            Text(String(format: "Peak %.1f %@", hi, unit))
                        }
                        .font(DCFTypography.label)
                        .monospacedDigit()
                        .foregroundStyle(palette.ink2)
                    } else {
                        Text("Need at least two samples to plot a chart.")
                            .font(DCFTypography.appBody)
                            .foregroundStyle(palette.ink2)
                    }
                }
            }
        }
    }

    // MARK: - Commands Tab

    private var commandsTab: some View {
        AldrinTray(palette: palette) {
            ForEach(exchanges.prefix(300)) { ex in
                AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                    VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                        HStack {
                            Text(ex.command)
                                .font(DCFTypography.monoCaption)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Text(String(format: "%.0f ms", ex.latencyMs))
                                .font(DCFTypography.label)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink3)
                        }
                        Text(ex.response.replacingOccurrences(of: "\r", with: " "))
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink2)
                            .lineLimit(3)
                    }
                }
            }
        }
    }

    // MARK: - Raw & Events Tab

    @ViewBuilder
    private var rawAndDiagnosticsTab: some View {
        AldrinPlate(palette: palette) {
            VStack(alignment: .leading, spacing: DCFSpacing.xs) {
                Text("Diagnostic events (\(diagnosticEvents.count))")
                    .font(DCFTypography.cardTitle)
                    .foregroundStyle(palette.ink)
                if diagnosticEvents.isEmpty {
                    Text("No diagnostic errors recorded in this session.")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                } else {
                    ForEach(diagnosticEvents) { ev in
                        VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                            HStack {
                                DiagnosticBadge(
                                    title: "\(ev.category.rawValue.capitalized) · \(ev.severity.rawValue.capitalized)",
                                    icon: ev.severity == .error ? "xmark.octagon" : "exclamationmark.triangle",
                                    color: ev.severity == .error ? palette.danger : palette.warning,
                                    foregroundColor: palette.ink
                                )
                                Spacer()
                                Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(DCFTypography.label)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink3)
                            }
                            Text(ev.message)
                                .font(DCFTypography.appBody)
                                .foregroundStyle(palette.ink)
                            if let cmd = ev.command {
                                Text("Command: \(cmd)")
                                    .font(DCFTypography.monoCaption)
                                    .foregroundStyle(palette.ink2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }

        AldrinTray(palette: palette) {
            ForEach(rawFrames.prefix(250)) { frame in
                AldrinPlate(palette: palette, cornerRadius: DCFRadius.nestedInTray, padding: DCFSpacing.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(frameDirectionLabel(frame.direction))
                                .font(DCFTypography.label)
                                .foregroundStyle(frame.direction == .outgoingWrite ? palette.info : palette.success)
                            if !frame.note.isEmpty {
                                Text(frame.note)
                                    .font(DCFTypography.label)
                                    .foregroundStyle(palette.ink2)
                            }
                            Spacer()
                            Text("\(frame.payload.count) B")
                                .font(DCFTypography.label)
                                .monospacedDigit()
                                .foregroundStyle(palette.ink3)
                        }
                        Text(frame.payload.map { String(format: "%02X", $0) }.joined(separator: " "))
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink2)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func keyValueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(DCFTypography.appBody).foregroundStyle(palette.ink2)
            Spacer()
            Text(value).font(DCFTypography.appBody).monospacedDigit().foregroundStyle(palette.ink)
        }
    }

    private func frameDirectionLabel(_ dir: TransportDirection) -> String {
        switch dir {
        case .outgoingWrite: return "TX"
        case .incomingNotify: return "RX"
        case .connectionEvent: return "Connection"
        case .diagnosticError: return "Error"
        }
    }

    private func loadTripData() async {
        isLoading = true
        let details = await tripRepository.loadDiagnosticDetails(for: manifest.tripId)
        rawFrames = details.frames
        samples = details.samples
        exchanges = details.exchanges
        diagnosticEvents = details.events
        integrity = tripRepository.loadIntegrity(for: manifest.tripId)
        if let firstSensor = samples.first?.sensorId {
            selectedChartSensorId = firstSensor
        }
        await replayController.loadTrip(manifest: manifest, exchanges: details.exchanges, sensors: session.allSensors)
        exportURL = await tripRepository.exportDiagnosticBundle(for: manifest.tripId)
        isLoading = false
    }
}
