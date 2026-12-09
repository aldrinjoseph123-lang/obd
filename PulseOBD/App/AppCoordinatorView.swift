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
    @State private var selectedTab = 0
    @State private var flashPhase = false

    private var palette: DCFPalette {
        DCFPalette.palette(
            for: session.config.theme.appearanceMode,
            signalChoice: session.config.theme.activeSignal
        )
    }

    private var hasActiveFault: Bool {
        !session.activeAnomalies.isEmpty
            || session.baselineAlerts.contains(where: { $0.tier == .urgent || $0.tier == .attention })
    }

    private var dockItems: [AldrinMobileDock.Item] {
        let faultOnVehicle = !session.dtcs.isEmpty
        let faultOnDash = hasActiveFault && !faultOnVehicle
        let tripNotice = !faultOnDash && !faultOnVehicle && session.recoveredAlertBanner != nil

        return [
            AldrinMobileDock.Item(
                id: 0,
                systemName: "gauge.with.dots.needle.67percent",
                accessibilityTitle: faultOnDash ? "Dashboard, active alert" : "Dashboard",
                statusTone: faultOnDash ? .danger : nil
            ),
            AldrinMobileDock.Item(
                id: 1,
                systemName: "waveform.path.ecg",
                accessibilityTitle: tripNotice ? "Trips, recovered session" : "Trips",
                statusTone: tripNotice ? .signal : nil
            ),
            AldrinMobileDock.Item(
                id: 2,
                systemName: "car.side",
                accessibilityTitle: faultOnVehicle ? "Car health, trouble codes present" : "Car health",
                statusTone: faultOnVehicle ? .danger : nil
            ),
            AldrinMobileDock.Item(
                id: 3,
                systemName: "slider.horizontal.3",
                accessibilityTitle: "Settings",
                statusTone: nil
            )
        ]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if session.config.theme.shiftLight && selectedTab == 0 {
                    shiftLightBar
                }

                Group {
                    switch selectedTab {
                    case 0:
                        DashboardView(publisher: publisher, replayController: replayController, palette: palette)
                    case 1:
                        TripsView(tripRepository: tripRepository, replayController: replayController, palette: palette)
                    case 2:
                        VehicleView(publisher: publisher, palette: palette)
                    default:
                        SettingsView(tripRepository: tripRepository, metricKitObserver: metricKitObserver, palette: palette)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            AldrinMobileDock(
                items: dockItems,
                selectedIndex: $selectedTab,
                palette: palette
            )
            .padding(.bottom, DCFSpacing.md)
        }
        .background(palette.bg.ignoresSafeArea())
        .preferredColorScheme(session.config.theme.appearanceMode.colorScheme)
        .tint(palette.signalMark)
        .environmentObject(session)
        .sheet(isPresented: $session.isShowingConnectionSheet) {
            ConnectionSheetView(bleManager: bleManager, tripRepository: tripRepository, palette: palette)
                .environmentObject(session)
        }
        .task {
            await session.performStartupRecovery()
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
                    if i < 8 { return palette.signalMark }
                    if i < 13 { return palette.warning }
                    return palette.danger
                }()
                Capsule()
                    .fill(isLit ? color : palette.line)
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, DCFSpacing.outerMargin)
        .padding(.vertical, DCFSpacing.xs)
        .background(palette.bg)
        .accessibilityHidden(true)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            session.config.theme.keepScreenOn && session.lifecycleState.isLiveOrSimulated
    }
}
