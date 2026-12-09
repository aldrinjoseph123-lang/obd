import SwiftUI

struct TripDetailAndReplayView: View {
    let manifest: TripManifest
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController

    @State private var activeTab = 0
    @State private var rawFrames: [CapturedRawFrame] = []
    @State private var samples: [StoredTelemetrySample] = []
    @State private var exchanges: [StoredProtocolExchange] = []
    @State private var diagnosticEvents: [DiagnosticEventRecord] = []
    @State private var integrity: TripIntegrity?
    @State private var selectedChartSensorId: String = "01:0C"
    @State private var exportURL: URL?
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $activeTab) {
                Text("Replay").tag(0)
                Text("Charts").tag(1)
                Text("Commands").tag(2)
                Text("Raw & Diag").tag(3)
            }
            .pickerStyle(.segmented)
            .padding()

            if isLoading {
                ProgressView("Loading trip capture…")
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
        .navigationTitle("Trip Diagnostics")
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
            Section("Offline Replay Pipeline") {
                Text("Replays the recorded ELM327 command/response stream through the same parser, formula engine, and telemetry publisher used for live driving.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Button {
                        if replayController.isPlaying {
                            replayController.pause()
                        } else if replayController.activeTrip?.tripId != manifest.tripId {
                            Task { await session.startOfflineReplay(for: manifest) }
                        } else {
                            replayController.play()
                        }
                    } label: {
                        Label(replayController.isPlaying ? "Pause" : "Play", systemImage: replayController.isPlaying ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepPrevious()
                        }
                    } label: {
                        Image(systemName: "backward.frame.fill")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Previous step")

                    Button {
                        Task {
                            if replayController.activeTrip?.tripId != manifest.tripId {
                                await session.startOfflineReplay(for: manifest)
                            }
                            await replayController.stepNext()
                        }
                    } label: {
                        Image(systemName: "forward.frame.fill")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Next step")
                }

                Picker("Speed", selection: $replayController.speed) {
                    ForEach(ReplaySpeed.allCases) { spd in
                        Text(spd.label).tag(spd)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Pause at response failures (Breakpoint)", isOn: $replayController.breakOnFailure)

                if replayController.totalFailuresCount > 0 {
                    Button {
                        Task { await replayController.jumpToNextFailure() }
                    } label: {
                        Label("Jump to next failure (\(replayController.totalFailuresCount) total)", systemImage: "ant.fill")
                    }
                }
            }

            if let reason = replayController.hitBreakpointReason {
                Section("Breakpoint Paused") {
                    Text(reason)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }

            if let step = replayController.currentStep {
                Section("Current Step (#\(step.id + 1) of \(replayController.steps.count))") {
                    LabeledContent("Command", value: step.exchange.command)
                    LabeledContent("Latency", value: String(format: "%.1f ms", step.exchange.latencyMs))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original Response (ASCII)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text(step.exchange.response.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(.system(.caption, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original Response (Hex)")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Text(step.rawHex)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    if step.decodedReadings.isEmpty {
                        Text(step.errorMessage ?? "Control/initialization command (no PID value decoded)")
                            .font(.caption)
                            .foregroundStyle(step.hasFailure ? .red : .secondary)
                    } else {
                        ForEach(step.decodedReadings, id: \.sensorId) { r in
                            HStack {
                                Text(session.sensor(for: r.sensorId)?.name ?? r.sensorId)
                                Spacer()
                                Text("\(String(format: "%.2f", r.value)) \(r.unit)")
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }

            Section("Manifest & Integrity") {
                LabeledContent("Status", value: manifest.status.rawValue.capitalized)
                LabeledContent("Firmware", value: manifest.firmware)
                LabeledContent("Protocol", value: manifest.protocolName)
                LabeledContent("Avg Sampling", value: String(format: "%.1f Hz", manifest.averageSamplingHz))
                if let integrity {
                    LabeledContent("Raw Capture", value: "\(integrity.rawFrameCount) frames (\(integrity.rawBytesLength) B)")
                    LabeledContent("SHA-256 (raw)", value: String(integrity.rawCaptureSHA256.prefix(16)) + "…")
                }
            }
        }
    }

    // MARK: - Telemetry Charts Tab

    private var chartsTab: some View {
        let availableSensorIds = Array(Set(samples.map(\.sensorId))).sorted()
        let filtered = samples.filter { $0.sensorId == selectedChartSensorId }

        return List {
            if availableSensorIds.isEmpty {
                Text("No decoded samples recorded in this trip.")
                    .foregroundStyle(.secondary)
            } else {
                Section("Sensor") {
                    Picker("Sensor", selection: $selectedChartSensorId) {
                        ForEach(availableSensorIds, id: \.self) { sid in
                            Text(session.sensor(for: sid)?.name ?? sid).tag(sid)
                        }
                    }
                }

                Section("Telemetry Graph (\(filtered.count) samples)") {
                    if filtered.count >= 2 {
                        let vals = filtered.map(\.value)
                        let lo = vals.min() ?? 0
                        let hi = max(lo + 0.001, vals.max() ?? 1)
                        VStack(alignment: .leading, spacing: 8) {
                            GeometryReader { geo in
                                Path { p in
                                    for (i, v) in vals.enumerated() {
                                        let x = geo.size.width * CGFloat(i) / CGFloat(vals.count - 1)
                                        let norm = (v - lo) / (hi - lo)
                                        let y = geo.size.height * (1 - CGFloat(norm))
                                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                }
                                .stroke(Color.accentColor, lineWidth: 2)
                            }
                            .frame(height: 180)

                            HStack {
                                Text(String(format: "Min: %.1f", lo))
                                Spacer()
                                Text(String(format: "Max: %.1f", hi))
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    } else {
                        Text("Need at least 2 samples to plot.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Commands Tab

    private var commandsTab: some View {
        List(exchanges.prefix(300)) { ex in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(ex.command)
                        .font(.system(.subheadline, design: .monospaced).weight(.bold))
                    Spacer()
                    Text(String(format: "%.0f ms", ex.latencyMs))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(ex.response.replacingOccurrences(of: "\r", with: " "))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Raw & Diagnostic Events Tab

    private var rawAndDiagnosticsTab: some View {
        List {
            Section("Diagnostic Events (\(diagnosticEvents.count))") {
                if diagnosticEvents.isEmpty {
                    Text("No errors or warnings logged.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(diagnosticEvents) { ev in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                DiagnosticBadge(
                                    title: "\(ev.category.rawValue.uppercased()) · \(ev.severity.rawValue.uppercased())",
                                    color: ev.severity == .error ? .red : .orange
                                )
                                Spacer()
                                Text(ev.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(ev.message)
                                .font(.caption)
                            if let cmd = ev.command {
                                Text("Command: \(cmd)")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Raw Transport Frames (\(rawFrames.count))") {
                ForEach(rawFrames.prefix(250)) { frame in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(frameDirectionLabel(frame.direction))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(frame.direction == .outgoingWrite ? .cyan : .green)
                            if !frame.note.isEmpty {
                                Text(frame.note)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(frame.payload.count) B")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(frame.payload.map { String(format: "%02X", $0) }.joined(separator: " "))
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func frameDirectionLabel(_ dir: TransportDirection) -> String {
        switch dir {
        case .outgoingWrite: return "TX →"
        case .incomingNotify: return "RX ←"
        case .connectionEvent: return "CONN"
        case .diagnosticError: return "ERR"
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
