import SwiftUI
import UIKit

struct AppCoordinatorView: View {
    @ObservedObject var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    @ObservedObject var bleManager: LiveBLEManager
    @ObservedObject var metricKitObserver: MetricKitObserver

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var selectedSection: PulseNavSection = .dashboard
    @State private var showDrawer = false
    @State private var showDriveModePicker = false
    @State private var showVehicleStatus = false
    @State private var showDriveView = false
    @State private var flashPhase = false

    private var palette: DCFPalette {
        DCFPalette.palette(
            for: session.config.theme.appearanceMode,
            signalChoice: session.config.theme.activeSignal,
            driveMode: session.config.theme.activeDriveMode,
            glassBlur: session.config.theme.isGlassBlurEnabled,
            systemColorScheme: systemColorScheme
        )
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .leading) {
                PulseModeBackdrop(
                    mode: session.config.theme.activeDriveMode,
                    isDark: palette.isDark,
                    elantraNBranding: session.config.theme.isElantraNBrandingEnabled
                )

                VStack(spacing: 0) {
                    if session.config.theme.shiftLight && selectedSection == .dashboard && session.lifecycleState.isLiveOrSimulated {
                        shiftLightBar
                    }

                    PulsePersistentHeader(
                        title: selectedSection == .dashboard ? nil : selectedSection.rawValue,
                        lifecycleState: session.lifecycleState,
                        driveMode: session.config.theme.activeDriveMode,
                        elantraNBranding: session.config.theme.isElantraNBrandingEnabled,
                        palette: palette,
                        onOpenDrawer: {
                            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28)) {
                                showDrawer = true
                            }
                        },
                        onTapMode: { showDriveModePicker = true },
                        onTapStatus: { selectedSection = .connection },
                        onTapFullscreen: selectedSection == .dashboard ? { showDriveView = true } : nil
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    Group {
                        switch selectedSection {
                        case .dashboard:
                            DashboardView(
                                publisher: publisher,
                                replayController: replayController,
                                palette: palette,
                                onOpenSensorInGraphs: { sid in
                                    var list = session.config.activeLiveGraphSeriesIds
                                    if !list.contains(sid) {
                                        list.append(sid)
                                        session.config.liveGraphSeriesIds = list
                                    }
                                    selectedSection = .liveGraphs
                                }
                            )
                        case .liveData:
                            LiveDataView(
                                publisher: publisher,
                                palette: palette,
                                onOpenSensorInGraphs: { sid in
                                    var list = session.config.activeLiveGraphSeriesIds
                                    if !list.contains(sid) {
                                        list.append(sid)
                                        session.config.liveGraphSeriesIds = list
                                    }
                                    selectedSection = .liveGraphs
                                }
                            )
                        case .liveGraphs:
                            LiveGraphsView(publisher: publisher, palette: palette)
                        case .trips:
                            TripsView(tripRepository: tripRepository, replayController: replayController, palette: palette)
                        case .alerts:
                            AlertsView(palette: palette)
                        case .customPids:
                            CustomPidsView(palette: palette)
                        case .connection:
                            ConnectionSheetView(
                                bleManager: bleManager,
                                tripRepository: tripRepository,
                                palette: palette,
                                isEmbedded: true
                            )
                        case .settings:
                            SettingsView(
                                tripRepository: tripRepository,
                                metricKitObserver: metricKitObserver,
                                palette: palette
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                PulseDrawerOverlay(
                    isPresented: $showDrawer,
                    selectedSection: $selectedSection,
                    lifecycleState: session.lifecycleState,
                    driveMode: session.config.theme.activeDriveMode,
                    elantraNBranding: session.config.theme.isElantraNBrandingEnabled,
                    palette: palette,
                    onOpenVehicleStatus: { showVehicleStatus = true },
                    onOpenConnection: { selectedSection = .connection }
                )
            }
            .toolbar(.hidden, for: .navigationBar)
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { val in
                        let dx = val.translation.width
                        let dy = val.translation.height
                        guard abs(dx) > abs(dy) * 1.6 else { return }
                        if val.startLocation.x < 40 && dx > 56 && !showDrawer {
                            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28)) {
                                showDrawer = true
                            }
                        } else if showDrawer && dx < -56 {
                            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.25)) {
                                showDrawer = false
                            }
                        }
                    }
            )
            .navigationDestination(isPresented: $showVehicleStatus) {
                Car3DView(publisher: publisher, palette: palette)
                    .environmentObject(session)
            }
        }
        .preferredColorScheme(session.config.theme.appearanceMode.preferredColorScheme)
        .tint(palette.ink)
        .environmentObject(session)
        .sheet(isPresented: $showDriveModePicker) {
            PulseDriveModePickerSheet(palette: palette)
                .environmentObject(session)
        }
        .sheet(isPresented: $session.isShowingConnectionSheet) {
            ConnectionSheetView(bleManager: bleManager, tripRepository: tripRepository, palette: palette)
                .environmentObject(session)
        }
        .fullScreenCover(isPresented: $showDriveView) {
            PulseDriveView(publisher: publisher, palette: palette)
                .environmentObject(session)
        }
        .task {
            await session.performStartupRecovery()
            if session.config.theme.shouldOpenInDriveView {
                showDriveView = true
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if session.isAtShiftPoint {
                    flashPhase.toggle()
                } else if flashPhase {
                    flashPhase = false
                }
            }
        }
        .onChange(of: session.lifecycleState) { _ in
            updateIdleTimer()
        }
        .onChange(of: session.config.theme.keepScreenOn) { _ in
            updateIdleTimer()
        }
        .onChange(of: session.config.theme.smoothGauges) { smooth in
            publisher.enableVSyncInterpolation = smooth
        }
        .onChange(of: scenePhase) { phase in
            session.setBackgroundMode(phase == .background)
            if phase == .background {
                session.scheduleBackgroundSyncIfNeeded()
            }
        }
    }

    private var shiftLightBar: some View {
        let ledCount = 16
        let activeCount = Int((session.shiftBarProgress * Double(ledCount)).rounded(.up))
        return HStack(spacing: DCFSpacing.xxs) {
            ForEach(0..<ledCount, id: \.self) { i in
                let isLit = session.isAtShiftPoint ? flashPhase : (i < activeCount)
                let color: Color = {
                    if i < 8 { return palette.accent }
                    if i < 13 { return palette.warning }
                    return palette.danger
                }()
                Capsule()
                    .fill(isLit ? color : palette.line)
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            session.config.theme.keepScreenOn && session.lifecycleState.isLiveOrSimulated
    }
}
