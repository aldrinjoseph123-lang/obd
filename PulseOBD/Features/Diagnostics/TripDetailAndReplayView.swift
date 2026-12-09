import SwiftUI
import UIKit

struct TripDetailAndReplayView: View {
    let manifest: TripManifest
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    let palette: DCFPalette

    @State private var activeTab = 0
    @State private var rawFrames: [CapturedRawFrame] = []
    @State private var samples: [StoredTelemetrySample] = []
    @State private var exchanges: [StoredProtocolExchange] = []
    @State private var diagnosticEvents: [DiagnosticEventRecord] = []
    @State private var integrity: TripIntegrity?
    @State private var selectedChartSensorId: String = "01:0C"
    @State private var exportURL: URL?
    @State private var envelopeCopyStatus: String?
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $activeTab) {
                Text("Replay").tag(0)
                Text("Charts").tag(1)
                Text("Commands").tag(2)
                Text("Raw & events").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(DCFSpacing.md)

            if isLoading {
                ProgressView("Loading trip capture")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch activeTab {
                case 0: replayTab
                case 1: chartsTab
                case 2: commandsTab
                default: rawAndDiagnosticsTab
                }
            }
        }
        .background(palette.bg)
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

    private var replayTab: some View {
        List {
            Section("Offline replay pipeline") {
                Text("Replays the recorded command stream through the same parser, formula engine, and telemetry engine used for live driving.")
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink2)

                HStack(spacing: DCFSpacing.xs) {
                    Button(replayController.isPlaying ? "Pause replay" : "Start replay") {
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
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepPrevious()
                        }
                    }

                    DCFIconButton(systemName: "forward.frame", accessibilityLabelText: "Next step", palette: palette) {
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepNext()
                        }
                    }
                }

                Picker("Speed", selection: $replayController.speed) {
                    ForEach(ReplaySpeed.allCases) { spd in
                        Text(spd.label).tag(spd)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Pause on response failures", isOn: $replayController.breakOnFailure)

                if replayController.totalFailuresCount > 0 {
                    Button("Jump to next failure (\(replayController.totalFailuresCount))") {
                        Task { await replayController.jumpToNextFailure() }
                    }
                    .buttonStyle(DCFButtonStyle(variant: .secondary, palette: palette))
                }
            }

            if let reason = replayController.hitBreakpointReason {
                Section("Breakpoint paused") {
                    DCFWarningCard(
                        isCritical: true,
                        cause: "Decoder failure at current frame",
                        impact: reason,
                        actionTitle: "Step next",
                        palette: palette
                    ) {
                        Task { await replayController.stepNext() }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            if let step = replayController.currentStep {
                Section("Step \(step.id + 1) of \(replayController.steps.count)") {
                    LabeledContent("Command", value: step.exchange.command)
                    LabeledContent("Latency", value: String(format: "%.1f ms", step.exchange.latencyMs))

                    VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                        Text("Original response (ASCII)")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Text(step.exchange.response.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink)
                    }

                    VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                        Text("Original response (Hex)")
                            .font(DCFTypography.label)
                            .foregroundStyle(palette.ink2)
                        Text(step.rawHex)
                            .font(DCFTypography.monoCaption)
                            .foregroundStyle(palette.ink2)
                    }

                    if step.decodedReadings.isEmpty {
                        Text(step.errorMessage ?? "Control or discovery command (no PID value decoded)")
                            .font(DCFTypography.body)
                            .foregroundStyle(step.hasFailure ? palette.danger : palette.ink2)
                    } else {
                        ForEach(step.decodedReadings, id: \.sensorId) { r in
                            HStack {
                                Text(session.sensor(for: r.sensorId)?.name ?? r.sensorId)
                                    .font(DCFTypography.body)
                                Spacer()
                                Text("\(String(format: "%.2f", r.value)) \(r.unit)")
                                    .font(DCFTypography.body)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink)
                            }
                        }
                    }
                }
            }

            Section("Manifest and integrity") {
                LabeledContent("Status", value: manifest.status.rawValue.capitalized)
                LabeledContent("Firmware", value: manifest.firmware)
                LabeledContent("Protocol", value: manifest.protocolName)
                LabeledContent("Average sampling", value: String(format: "%.1f Hz", manifest.averageSamplingHz))
                if let integrity {
                    LabeledContent("Raw capture", value: "\(integrity.rawFrameCount) frames (\(integrity.rawBytesLength) B)")
                    LabeledContent("Raw SHA-256", value: String(integrity.rawCaptureSHA256.prefix(16)) + "…")
                }
                Button("Copy Unified Sync Envelope (v2.0)") {
                    Task {
                        if let json = await session.buildEnvelopeJSON(for: manifest) {
                            UIPasteboard.general.string = json
                            envelopeCopyStatus = "Columnar envelope JSON copied to clipboard."
                        } else {
                            envelopeCopyStatus = "Unable to build envelope for this trip."
                        }
                    }
                }
                if let envelopeCopyStatus {
                    Text(envelopeCopyStatus)
                        .font(DCFTypography.label)
                        .foregroundStyle(palette.info)
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Telemetry Charts Tab (V-01..V-06)

    private var chartsTab: some View {
        let availableSensorIds = Array(Set(samples.map(\.sensorId))).sorted()
        let filtered = samples.filter { $0.sensorId == selectedChartSensorId }
        let selectedSensor = session.sensor(for: selectedChartSensorId)

        return List {
            if availableSensorIds.isEmpty {
                Text("No decoded telemetry samples recorded in this trip.")
                    .font(DCFTypography.body)
                    .foregroundStyle(palette.ink2)
            } else {
                Section("Sensor") {
                    Picker("Sensor", selection: $selectedChartSensorId) {
                        ForEach(availableSensorIds, id: \.self) { sid in
                            Text(session.sensor(for: sid)?.name ?? sid).tag(sid)
                        }
                    }
                }

                Section("Telemetry series (\(filtered.count) samples)") {
                    if filtered.count >= 2 {
                        let vals = filtered.map(\.value)
                        let lo = vals.min() ?? 0
                        let hi = max(lo + 0.001, vals.max() ?? 1)
                        let latestVal = vals.last ?? 0
                        let unit = selectedSensor?.unit ?? ""

                        VStack(alignment: .leading, spacing: DCFSpacing.sm) {
                            // V-01: Value printed beside/above chart at card-numeral size
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.1f", latestVal))
                                    .font(DCFTypography.cardNumeral)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink)
                                Text(unit)
                                    .font(DCFTypography.body)
                                    .foregroundStyle(palette.ink3)
                                Spacer()
                                Text(String(format: "Range %.1f – %.1f %@", lo, hi, unit))
                                    .font(DCFTypography.label)
                                    .monospacedDigit()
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
                            .frame(height: 160)

                            HStack {
                                Text(String(format: "Low %.1f %@", lo, unit))
                                Spacer()
                                Text(String(format: "Peak %.1f %@", hi, unit))
                            }
                            .font(DCFTypography.label)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink2)
                        }
                        .padding(.vertical, DCFSpacing.xs)
                    } else {
                        Text("Need at least two samples to plot a chart.")
                            .font(DCFTypography.body)
                            .foregroundStyle(palette.ink2)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Commands Tab

    private var commandsTab: some View {
        List(exchanges.prefix(300)) { ex in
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
            .padding(.vertical, 2)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Raw & Diagnostic Events Tab

    private var rawAndDiagnosticsTab: some View {
        List {
            Section("Diagnostic events (\(diagnosticEvents.count))") {
                if diagnosticEvents.isEmpty {
                    Text("No errors or warnings recorded.")
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink2)
                } else {
                    ForEach(diagnosticEvents) { ev in
                        VStack(alignment: .leading, spacing: DCFSpacing.xxs) {
                            HStack {
                                DiagnosticBadge(
                                    title: "\(ev.category.rawValue.capitalized) · \(ev.severity.rawValue.capitalized)",
                                    icon: ev.severity == .error ? "xmark.octagon" : "exclamationmark.triangle",
                                    color: ev.severity == .error ? palette.danger : palette.warning
                                )
                                Spacer()
                                Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(DCFTypography.label)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.ink3)
                            }
                            Text(ev.message)
                                .font(DCFTypography.body)
                                .foregroundStyle(palette.ink)
                            if let cmd = ev.command {
                                Text("Command: \(cmd)")
                                    .font(DCFTypography.monoCaption)
                                    .foregroundStyle(palette.ink2)
                            }
                        }
                    }
                }
            }

            Section("Raw transport frames (\(rawFrames.count))") {
                ForEach(rawFrames.prefix(250)) { frame in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(frameDirectionLabel(frame.direction))
                                .font(DCFTypography.labelMedium)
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
        .scrollContentBackground(.hidden)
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
