import SwiftUI
import UIKit

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedTab = 0
    @State private var flashPhase = false

    private var theme: DriveTheme { store.config.theme.driveTheme }

    var body: some View {
        VStack(spacing: 0) {
            if store.config.theme.shiftLight {
                shiftLightBar
            }
            connectionStrip

            TabView(selection: $selectedTab) {
                DashboardView()
                    .tabItem {
                        Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    .tag(0)

                Car3DView()
                    .tabItem {
                        Label("3D Car", systemImage: "car.side.fill")
                    }
                    .tag(1)

                SensorsAndPIDsView()
                    .tabItem {
                        Label("Sensors", systemImage: "list.bullet.rectangle.portrait")
                    }
                    .tag(2)

                TripsAndAlertsView()
                    .tabItem {
                        Label("Alerts & Trips", systemImage: "bell.badge")
                    }
                    .tag(3)

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                    .tag(4)
            }
            .tint(theme.primaryAccent)
        }
        .background(theme.backgroundBottom.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $store.isShowingConnectionSheet) {
            ConnectionSheetView()
                .environmentObject(store)
        }
        .onChange(of: store.ble.connectionState) { _ in
            updateIdleTimer()
        }
        .onChange(of: store.config.theme.keepScreenOn) { _ in
            updateIdleTimer()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if store.isAtShiftPoint {
                    flashPhase.toggle()
                } else if flashPhase {
                    flashPhase = false
                }
            }
        }
    }

    private var shiftLightBar: some View {
        let ledCount = 16
        let activeCount = Int((store.shiftBarProgress * Double(ledCount)).rounded(.up))
        return HStack(spacing: 4) {
            ForEach(0..<ledCount, id: \.self) { i in
                let isLit = store.isAtShiftPoint ? flashPhase : (i < activeCount)
                let color: Color = {
                    if i < 6 { return .green }
                    if i < 11 { return theme.primaryAccent }
                    if i < 14 { return .orange }
                    return theme.secondaryAccent
                }()
                Capsule()
                    .fill(isLit ? color : Color.white.opacity(0.08))
                    .frame(height: 5)
                    .shadow(color: isLit ? color.opacity(0.75) : .clear, radius: 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(theme.backgroundTop)
    }

    private var connectionStrip: some View {
        HStack(spacing: 10) {
            Button {
                store.isShowingConnectionSheet = true
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 8, height: 8)
                    Text(store.ble.connectionState.label)
                        .font(.urbanist(12, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if store.ble.connectionState.isConnectedOrDemo && store.pollingHz > 0 {
                        Text(String(format: "· %.0f Hz", store.pollingHz))
                            .font(.urbanist(11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.bold())
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.glassFill, in: Capsule())
                .overlay(Capsule().stroke(theme.glassBorder, lineWidth: 1))
            }

            Spacer()

            if let v = store.values["01:42"] ?? store.ble.adapterBatteryVoltage {
                Text(String(format: "%.1f V", v))
                    .font(.urbanist(12, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(theme.backgroundTop)
    }

    private var statusDotColor: Color {
        switch store.ble.connectionState {
        case .connected: return .green
        case .demo: return theme.primaryAccent
        case .scanning, .connecting, .initializing: return .orange
        case .error: return .red
        case .disconnected: return .gray
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled =
            store.config.theme.keepScreenOn && store.ble.connectionState.isConnectedOrDemo
    }
}
