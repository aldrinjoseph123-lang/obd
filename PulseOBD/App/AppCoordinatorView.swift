import SwiftUI
import UIKit

struct AppCoordinatorView: View {
    @ObservedObject var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @ObservedObject var tripRepository: TripRepository
    @ObservedObject var replayController: ReplayController
    @ObservedObject var bleManager: LiveBLEManager
    @ObservedObject var metricKitObserver: MetricKitObserver

    @State private var selectedTab = 0
    @State private var flashPhase = false

    private var theme: DriveTheme { session.config.theme.driveTheme }

    var body: some View {
        VStack(spacing: 0) {
            if session.config.theme.shiftLight {
                shiftLightBar
            }

            TabView(selection: $selectedTab) {
                DashboardView(publisher: publisher, replayController: replayController)
                    .tabItem { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                    .tag(0)

                TripsView(tripRepository: tripRepository, replayController: replayController)
                    .tabItem { Label("Trips", systemImage: "waveform.path.ecg") }
                    .tag(1)

                VehicleView(publisher: publisher)
                    .tabItem { Label("Vehicle", systemImage: "car.side.fill") }
                    .tag(2)

                SettingsView(tripRepository: tripRepository, metricKitObserver: metricKitObserver)
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(3)
            }
            .tint(theme.primaryAccent)
        }
        .environmentObject(session)
        .sheet(isPresented: $session.isShowingConnectionSheet) {
            ConnectionSheetView(bleManager: bleManager, tripRepository: tripRepository)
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
    }

    private var shiftLightBar: some View {
        let ledCount = 16
        let activeCount = Int((session.shiftBarProgress * Double(ledCount)).rounded(.up))
        return HStack(spacing: 4) {
            ForEach(0..<ledCount, id: \.self) { i in
                let isLit = session.isAtShiftPoint ? flashPhase : (i < activeCount)
                let color: Color = {
                    if i < 6 { return .green }
                    if i < 11 { return theme.primaryAccent }
                    if i < 14 { return .orange }
                    return theme.secondaryAccent
                }()
                Capsule()
                    .fill(isLit ? color : Color.primary.opacity(0.08))
                    .frame(height: 5)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 5)
        .background(PulseSurface.groupedBackground)
        .accessibilityHidden(true)
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            session.config.theme.keepScreenOn && session.lifecycleState.isLiveOrSimulated
    }
}
