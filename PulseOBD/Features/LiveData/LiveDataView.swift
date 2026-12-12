import SwiftUI

struct LiveDataView: View {
    enum FilterChip: String, CaseIterable, Identifiable {
        case all = "All"
        case engine = "Engine"
        case temps = "Temperatures"
        case fuel = "Fuel"
        case airBoost = "Air & Boost"
        case drivetrain = "Drivetrain"
        case electrical = "Electrical"
        case elantraN = "Elantra N"

        var id: String { rawValue }
    }

    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    let palette: DCFPalette
    var onOpenSensorInGraphs: ((String) -> Void)? = nil

    @State private var searchText = ""
    @State private var selectedChip: FilterChip = .all
    @State private var showUnsupported = false
    @State private var detailSensorId: String?

    private var filteredSensors: [OBDSensor] {
        session.allSensors.filter { sensor in
            let matchesQuery: Bool
            if searchText.isEmpty {
                matchesQuery = true
            } else {
                matchesQuery = sensor.name.localizedCaseInsensitiveContains(searchText)
                    || sensor.shortLabel.localizedCaseInsensitiveContains(searchText)
                    || sensor.command.localizedCaseInsensitiveContains(searchText)
            }
            guard matchesQuery else { return false }

            if !showUnsupported && session.lifecycleState.isLiveOrSimulated && !session.supportedStandardPIDs.isEmpty {
                if !sensor.isCustom && !sensor.id.hasPrefix("derived:") && !session.supportedStandardPIDs.contains(sensor.id) {
                    return false
                }
            }

            switch selectedChip {
            case .all: return true
            case .engine: return sensor.category == .engine
            case .temps: return sensor.category == .temps
            case .fuel: return sensor.category == .fuel
            case .airBoost: return sensor.category == .airBoost
            case .drivetrain: return sensor.category == .drivetrain
            case .electrical: return sensor.category == .chassis
            case .elantraN: return sensor.isElantraNPack || sensor.category == .custom
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.ink3)
                    TextField("Search \(session.allSensors.count) sensors", text: $searchText)
                        .font(DCFTypography.body)
                        .foregroundStyle(palette.ink)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(
                    PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 14)
                        .fill(palette.glassFill)
                )
                .overlay(
                    PulseCardShape(isChamfered: palette.driveMode == .n, cornerRadius: 14)
                        .stroke(palette.glassEdge, lineWidth: 0.9)
                )

                FlowLayoutChips(items: FilterChip.allCases, selected: $selectedChip, palette: palette)

                if session.lifecycleState.isLiveOrSimulated {
                    Toggle("Show unsupported PIDs", isOn: $showUnsupported)
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                        .tint(palette.action)
                } else {
                    Text("Connect to see which sensors your car reports. Only sensors on screen are polled, for maximum speed.")
                        .font(DCFTypography.appBody)
                        .foregroundStyle(palette.ink2)
                }

                let activeUnits = session.config.activeUnits
                PulseGlassCard(palette: palette, cornerRadius: 20, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filteredSensors.enumerated()), id: \.element.id) { idx, sensor in
                            let rawVal = publisher.snapshot.values[sensor.id]
                            let formatted = sensor.formatValue(rawVal, units: activeUnits)
                            let unit = sensor.displayUnit(activeUnits)
                            Button {
                                AldrinHaptics.tap()
                                detailSensorId = sensor.id
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(sensor.name)
                                            .font(DCFTypography.urbanist(15, weight: .regular))
                                            .foregroundStyle(palette.ink)
                                        Text(subtitle(for: sensor))
                                            .font(DCFTypography.urbanist(12, weight: .regular))
                                            .foregroundStyle(palette.ink3)
                                    }
                                    Spacer()
                                    Text(rawVal == nil ? "—" : "\(formatted)\(unit.isEmpty ? "" : " \(unit)")")
                                        .font(DCFTypography.urbanist(15, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(rawVal == nil ? palette.ink3 : palette.ink)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            }
                            .buttonStyle(.plain)

                            if idx < filteredSensors.count - 1 {
                                Rectangle()
                                    .fill(palette.line)
                                    .frame(height: 1)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                }

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .onAppear {
            session.extraMonitoredSensorIds = Set(filteredSensors.prefix(12).map(\.id))
        }
        .onChange(of: selectedChip) { _ in
            session.extraMonitoredSensorIds = Set(filteredSensors.prefix(12).map(\.id))
        }
        .onChange(of: searchText) { _ in
            session.extraMonitoredSensorIds = Set(filteredSensors.prefix(12).map(\.id))
        }
        .onDisappear {
            session.extraMonitoredSensorIds = []
        }
        .sheet(item: Binding(
            get: { detailSensorId.map { DashboardWidget(id: "live_\($0)", sensorId: $0, style: .sparkline) } },
            set: { if $0 == nil { detailSensorId = nil } }
        )) { widget in
            PulseTileDetailSheet(
                publisher: publisher,
                widget: widget,
                palette: palette,
                onEdit: {},
                onOpenInGraph: { sid in onOpenSensorInGraphs?(sid) }
            )
            .environmentObject(session)
        }
    }

    private func subtitle(for sensor: OBDSensor) -> String {
        if sensor.isElantraNPack {
            return "Hyundai engine data · \(sensor.command)"
        }
        if sensor.command.isEmpty {
            return "Calculated telemetry"
        }
        return "OBD PID \(sensor.command)"
    }
}

private struct FlowLayoutChips<Item: Hashable & RawRepresentable & Identifiable>: View where Item.RawValue == String {
    let items: [Item]
    @Binding var selected: Item
    let palette: DCFPalette

    var body: some View {
        PulseFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(items) { item in
                let active = item == selected
                Button {
                    AldrinHaptics.tap()
                    selected = item
                } label: {
                    Text(item.rawValue)
                        .font(DCFTypography.urbanist(13, weight: active ? .medium : .regular))
                        .foregroundStyle(active ? palette.onAction : palette.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(active ? palette.action : palette.glassFill))
                        .overlay(Capsule().stroke(palette.glassEdge, lineWidth: active ? 0 : 0.9))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
