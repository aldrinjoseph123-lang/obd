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
        DCFPalette.palette(for: session.config.theme.appearanceMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.config.theme.shiftLight {
                shiftLightBar
            }

            TabView(selection: $selectedTab) {
                DashboardView(publisher: publisher, replayController: replayController, palette: palette)
                    .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                    .tag(0)

                TripsView(tripRepository: tripRepository, replayController: replayController, palette: palette)
                    .tabItem { Label("Trips", systemImage: "waveform.path.ecg") }
                    .tag(1)

                VehicleView(publisher: publisher, palette: palette)
                    .tabItem { Label("Vehicle", systemImage: "car.side") }
                    .tag(2)

                SettingsView(tripRepository: tripRepository, metricKitObserver: metricKitObserver, palette: palette)
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(3)
            }
            .tint(palette.accent)
        }
        .background(palette.bg.ignoresSafeArea())
        .preferredColorScheme(session.config.theme.appearanceMode.colorScheme)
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
                    if i < 8 { return palette.success }
                    if i < 13 { return palette.warning }
                    return palette.danger
                }()
                Capsule()
                    .fill(isLit ? color : palette.line)
                    .frame(height: 4)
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
