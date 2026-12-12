import XCTest
import SwiftUI
import UIKit
@testable import PulseOBD

@MainActor
final class VisualSnapshotTests: XCTestCase {
    private var reusableWindow: UIWindow?

    private var snapshotOutputDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("ui_snapshots", isDirectory: true)
    }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: snapshotOutputDir, withIntermediateDirectories: true)
    }

    func testRenderAndValidateAllAndroidParityScreens() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("SnapshotState_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let ble = LiveBLEManager()
        let engine = TelemetryEngine()
        let publisher = TelemetryPublisher(engine: engine)
        let repo = TripRepository(baseDirectory: tmp)
        let replay = ReplayController(telemetryEngine: engine, telemetryPublisher: publisher)
        let metricKit = MetricKitObserver()
        let syncQueue = SyncQueueRepository(baseDirectory: tmp)
        let notif = SafetyNotificationManager()
        let session = SessionManager(
            bleManager: ble,
            telemetryEngine: engine,
            telemetryPublisher: publisher,
            tripRepository: repo,
            replayController: replay,
            metricKitObserver: metricKit,
            syncQueue: syncQueue,
            notificationManager: notif
        )

        let baseTs = Date().addingTimeInterval(-12)
        let sampleSeries: [(Double, Double, Double, Double, Double)] = [
            (2150, 58, 72, 86, 94),
            (2650, 64, 88, 87, 95),
            (3180, 74, 102, 88, 96),
            (3840, 86, 114, 89, 97),
            (4280, 94, 118, 89, 98)
        ]
        for (idx, step) in sampleSeries.enumerated() {
            let ts = baseTs.addingTimeInterval(Double(idx) * 1.4)
            await engine.ingest([
                DecodedReading(sensorId: "01:0C", value: step.0, rawBytes: [], unit: "rpm", timestamp: ts),
                DecodedReading(sensorId: "01:0D", value: step.1, rawBytes: [], unit: "km/h", timestamp: ts),
                DecodedReading(sensorId: "derived:boost", value: step.2, rawBytes: [], unit: "kPa", timestamp: ts),
                DecodedReading(sensorId: "01:05", value: step.3, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "C:n_oil", value: step.4, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "C:n_tp", value: 112.0, rawBytes: [], unit: "kPa", timestamp: ts),
                DecodedReading(sensorId: "C:n_dct1", value: 84.0, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "01:11", value: 42.0, rawBytes: [], unit: "%", timestamp: ts),
                DecodedReading(sensorId: "01:0E", value: 16.5, rawBytes: [], unit: "°", timestamp: ts),
                DecodedReading(sensorId: "01:2F", value: 64.0, rawBytes: [], unit: "%", timestamp: ts),
                DecodedReading(sensorId: "01:42", value: 14.3, rawBytes: [], unit: "V", timestamp: ts),
                DecodedReading(sensorId: "01:0F", value: 31.0, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "C:n_gear", value: 4.0, rawBytes: [], unit: "", timestamp: ts)
            ])
        }
        await publisher.refreshImmediately()

        let recorder = try repo.createTripRecorder(adapterName: "OBDLink CX", transportKind: .simulator, vehicleName: "2024 Hyundai Elantra N")
        let simClient = ELM327Client(transport: SimulatorTransport(), observer: recorder)
        _ = try await simClient.initialize(adaptiveTiming: true)
        _ = try await simClient.sendCommand("010C")
        await recorder.recordDecodedReadings(
            [
                DecodedReading(sensorId: "01:0C", value: 3850, rawBytes: [], unit: "rpm", timestamp: Date()),
                DecodedReading(sensorId: "01:05", value: 89, rawBytes: [], unit: "°C", timestamp: Date())
            ],
            currentHz: 18.0
        )
        let (manifest, _) = await recorder.finalize(status: .completed)
        await simClient.stop()
        await repo.recoverAndReload()

        let darkEco = DCFPalette.palette(for: .opsDark, signalChoice: .mint, driveMode: .eco, glassBlur: true)

        // 1. Live Dashboard in Dark + ECO Topographic Mode
        session.config.theme.appearanceMode = .opsDark
        session.config.theme.driveMode = .eco
        session.activePageIndex = 0
        let dashEcoImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .dark,
            name: "01_dash_dark_eco"
        )
        assertPixelBrightness(dashEcoImg, expectDarkBackground: true, label: "Dark ECO dashboard")

        // 2. Dashboard in Light + N Mode (Chamfered corners + Page 7 + Circuit Curbs)
        session.config.theme.appearanceMode = .calmLight
        session.config.theme.driveMode = .n
        session.activePageIndex = 6
        let dashLightNImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .light,
            name: "02_dash_light_n"
        )
        assertPixelBrightness(dashLightNImg, expectDarkBackground: false, label: "Light N dashboard")

        // Restore Dark + ECO for remaining screens
        session.config.theme.appearanceMode = .opsDark
        session.config.theme.driveMode = .eco
        session.activePageIndex = 0

        // 3. Slide-Out Drawer Overlay
        let drawerImg = await renderSnapshot(
            ZStack(alignment: .leading) {
                PulseModeBackdrop(mode: .eco, isDark: true, elantraNBranding: true)
                PulseDrawerOverlay(
                    isPresented: .constant(true),
                    selectedSection: .constant(.dashboard),
                    lifecycleState: session.lifecycleState,
                    driveMode: .eco,
                    elantraNBranding: true,
                    palette: darkEco,
                    onOpenVehicleStatus: {},
                    onOpenConnection: {}
                )
            },
            colorScheme: .dark,
            name: "03_drawer_dark_eco"
        )
        assertNonBlank(drawerImg, label: "Drawer overlay")

        // 4. Live Data Sensor Browser
        let liveDataImg = await renderSnapshot(
            ZStack {
                PulseModeBackdrop(mode: .eco, isDark: true)
                LiveDataView(publisher: publisher, palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "04_livedata_dark_eco"
        )
        assertNonBlank(liveDataImg, label: "Live data view")

        // 5. Live Graphs
        let liveGraphsImg = await renderSnapshot(
            ZStack {
                PulseModeBackdrop(mode: .eco, isDark: true)
                LiveGraphsView(publisher: publisher, palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "05_livegraphs_dark_eco"
        )
        assertNonBlank(liveGraphsImg, label: "Live graphs view")

        // 6. Alerts
        let alertsImg = await renderSnapshot(
            ZStack {
                PulseModeBackdrop(mode: .eco, isDark: true)
                AlertsView(palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "06_alerts_dark_eco"
        )
        assertNonBlank(alertsImg, label: "Alerts view")

        // 7. Custom PIDs
        let customPidsImg = await renderSnapshot(
            ZStack {
                PulseModeBackdrop(mode: .eco, isDark: true)
                CustomPidsView(palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "07_custompids_dark_eco"
        )
        assertNonBlank(customPidsImg, label: "Custom PIDs view")

        // 8. Trips & Replay Detail
        let tripsImg = await renderSnapshot(
            NavigationStack {
                ZStack {
                    PulseModeBackdrop(mode: .eco, isDark: true)
                    TripsView(tripRepository: repo, replayController: replay, palette: darkEco)
                        .environmentObject(session)
                }
            },
            colorScheme: .dark,
            name: "08_trips_dark_eco"
        )
        assertNonBlank(tripsImg, label: "Trips view")

        let replayDetailImg = await renderSnapshot(
            NavigationStack {
                TripDetailAndReplayView(
                    manifest: manifest,
                    tripRepository: repo,
                    replayController: replay,
                    palette: darkEco
                )
                .environmentObject(session)
            },
            colorScheme: .dark,
            name: "08b_trip_replay_dark_eco"
        )
        assertNonBlank(replayDetailImg, label: "Replay detail view")

        // 9. Vehicle Status
        let vehImg = await renderSnapshot(
            NavigationStack {
                Car3DView(publisher: publisher, palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "09_vehicle_status_3d"
        )
        assertNonBlank(vehImg, label: "Vehicle 3D status view")

        // 10. Settings (Units, 4 Drive Mode Artwork Cards, Display)
        let settingsImg = await renderSnapshot(
            ZStack {
                PulseModeBackdrop(mode: .eco, isDark: true)
                SettingsView(tripRepository: repo, metricKitObserver: metricKit, palette: darkEco)
                    .environmentObject(session)
            },
            colorScheme: .dark,
            name: "10_settings_dark_eco"
        )
        assertNonBlank(settingsImg, label: "Settings view")

        // 11. Connection View
        let connImg = await renderSnapshot(
            ConnectionSheetView(bleManager: ble, tripRepository: repo, palette: darkEco)
                .environmentObject(session),
            colorScheme: .dark,
            name: "11_connection_dark_eco"
        )
        assertNonBlank(connImg, label: "Connection view")

        // 12. Compact iPhone SE Dashboard (375x667)
        let seDashImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .dark,
            size: CGSize(width: 375, height: 667),
            name: "01b_dash_compact_se"
        )
        assertNonBlank(seDashImg, label: "Compact SE dashboard", expectedSize: CGSize(width: 375, height: 667))

        // 13. Landscape Dashboard (852x393)
        let landDashImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .dark,
            size: CGSize(width: 852, height: 393),
            name: "01c_dash_landscape"
        )
        assertNonBlank(landDashImg, label: "Landscape dashboard", expectedSize: CGSize(width: 852, height: 393))

        // 14. Customise Mode Dashboard
        session.isCustomisingDashboard = true
        let customDashImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .dark,
            name: "01d_dash_customise"
        )
        session.isCustomisingDashboard = false
        assertNonBlank(customDashImg, label: "Customise dashboard")

        // 15. Tile Detail Sheet (Oil temp)
        if let oilWidget = session.currentPage?.widgets.first(where: { $0.sensorId == "C:n_oil" }) {
            let detailImg = await renderSnapshot(
                PulseTileDetailSheet(
                    publisher: publisher,
                    widget: oilWidget,
                    palette: darkEco,
                    onEdit: {},
                    onOpenInGraph: { _ in }
                )
                .environmentObject(session),
                colorScheme: .dark,
                name: "01e_tile_detail_oiltemp"
            )
            assertNonBlank(detailImg, label: "Tile detail sheet")
        }

        // 16. Landscape Drive View (852x393 split layout)
        let driveLandImg = await renderSnapshot(
            PulseDriveView(publisher: publisher, palette: darkEco)
                .environmentObject(session),
            colorScheme: .dark,
            size: CGSize(width: 852, height: 393),
            name: "01f_drive_view_landscape"
        )
        assertNonBlank(driveLandImg, label: "Landscape Drive view", expectedSize: CGSize(width: 852, height: 393))

        // Close SQLite handles cleanly before removing temporary test directory
        reusableWindow?.isHidden = true
        reusableWindow?.rootViewController = nil
        reusableWindow = nil
        await syncQueue.close()
        try? FileManager.default.removeItem(at: tmp)
    }

    private func renderSnapshot<V: View>(
        _ view: V,
        colorScheme: ColorScheme,
        size: CGSize = CGSize(width: 393, height: 852),
        settleNs: UInt64 = 300_000_000,
        name: String
    ) async -> UIImage {
        let groundUIColor: UIColor = (colorScheme == .dark)
            ? UIColor(red: 0.03, green: 0.06, blue: 0.06, alpha: 1.0)
            : UIColor(red: 0.90, green: 0.93, blue: 0.96, alpha: 1.0)
        let host = UIHostingController(rootView: view.preferredColorScheme(colorScheme))
        host.overrideUserInterfaceStyle = (colorScheme == .dark ? .dark : .light)
        host.view.backgroundColor = groundUIColor

        let window: UIWindow
        if let existing = reusableWindow {
            window = existing
            window.frame = CGRect(origin: .zero, size: size)
        } else if let activeScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: activeScene)
            window.frame = CGRect(origin: .zero, size: size)
            reusableWindow = window
        } else {
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
            reusableWindow = window
        }
        window.backgroundColor = groundUIColor
        window.rootViewController = host
        window.makeKeyAndVisible()

        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        NSLog("[Snapshot] capturing %@", name)
        try? await Task.sleep(nanoseconds: settleNs)
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }

        NSLog("[Snapshot] captured %@", name)

        if let png = image.pngData() {
            let fileURL = snapshotOutputDir.appendingPathComponent("\(name).png")
            try? png.write(to: fileURL)
        }

        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        return image
    }

    private func assertNonBlank(_ image: UIImage, label: String, expectedSize: CGSize = CGSize(width: 393, height: 852)) {
        XCTAssertEqual(image.size.width, expectedSize.width, accuracy: 1, "\(label) width mismatch")
        XCTAssertEqual(image.size.height, expectedSize.height, accuracy: 1, "\(label) height mismatch")
        guard let cg = image.cgImage else {
            XCTFail("\(label) missing CGImage")
            return
        }
        XCTAssertGreaterThan(cg.width, Int(expectedSize.width * 1.5))
        XCTAssertGreaterThan(cg.height, Int(expectedSize.height * 1.5))
    }

    private func assertPixelBrightness(_ image: UIImage, expectDarkBackground: Bool, label: String) {
        assertNonBlank(image, label: label)
        guard let cg = image.cgImage,
              let cropped = cg.cropping(to: CGRect(x: 12, y: 12, width: 1, height: 1)) else {
            XCTFail("\(label) unable to inspect pixels")
            return
        }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("\(label) unable to create RGB context")
            return
        }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let lum = (Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])) / (3.0 * 255.0)

        if expectDarkBackground {
            XCTAssertLessThan(lum, 0.25, "\(label) expected dark background, got lum=\(lum) rgb=\(pixel)")
        } else {
            XCTAssertGreaterThan(lum, 0.65, "\(label) expected bright Light background, got lum=\(lum) rgb=\(pixel)")
        }
    }
}
