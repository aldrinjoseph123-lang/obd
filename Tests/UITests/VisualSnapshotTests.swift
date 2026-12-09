import XCTest
import SwiftUI
import UIKit
@testable import PulseOBD

@MainActor
final class VisualSnapshotTests: XCTestCase {
    private var snapshotOutputDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("ui_snapshots", isDirectory: true)
    }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: snapshotOutputDir, withIntermediateDirectories: true)
    }

    func testRenderAndValidateAllScreensAcrossNightAndDay() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("SnapshotState_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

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

        // Seed realistic multi-step Elantra N telemetry history for sparklines, dials & range rulers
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
                DecodedReading(sensorId: "C:n_dct1", value: 84.0, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "01:11", value: 42.0, rawBytes: [], unit: "%", timestamp: ts),
                DecodedReading(sensorId: "01:2F", value: 64.0, rawBytes: [], unit: "%", timestamp: ts),
                DecodedReading(sensorId: "01:42", value: 14.3, rawBytes: [], unit: "V", timestamp: ts),
                DecodedReading(sensorId: "01:0F", value: 31.0, rawBytes: [], unit: "°C", timestamp: ts),
                DecodedReading(sensorId: "C:n_gear", value: 4.0, rawBytes: [], unit: "", timestamp: ts)
            ])
        }
        await publisher.refreshImmediately()

        // Create a real recorded trip so TripsView and TripDetailAndReplayView have rich diagnostics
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

        let nightLime = DCFPalette.palette(for: .opsDark, signalChoice: .lime)
        let dayOrange = DCFPalette.palette(for: .calmLight, signalChoice: .orange)

        // 1. Live App Coordinator Shell (Night + Lime + Floating Dock)
        session.config.theme.appearanceMode = .opsDark
        session.config.theme.signal = .lime
        let coordImg = await renderSnapshot(
            AppCoordinatorView(
                session: session,
                publisher: publisher,
                tripRepository: repo,
                replayController: replay,
                bleManager: ble,
                metricKitObserver: metricKit
            ),
            colorScheme: .dark,
            name: "01_app_dashboard_night_lime"
        )
        assertPixelBrightness(coordImg, expectDarkBackground: true, label: "Night dashboard")

        // 2. Dashboard in Day + Orange Signal
        session.config.theme.appearanceMode = .calmLight
        session.config.theme.signal = .orange
        let dayDashImg = await renderSnapshot(
            DashboardView(publisher: publisher, replayController: replay, palette: dayOrange)
                .environmentObject(session),
            colorScheme: .light,
            name: "02_dashboard_day_orange"
        )
        assertPixelBrightness(dayDashImg, expectDarkBackground: false, label: "Day dashboard")

        // Restore Night + Lime for subsequent screen captures
        session.config.theme.appearanceMode = .opsDark
        session.config.theme.signal = .lime

        // 3. Vehicle Health Stage & Architectural Diagram
        let vehImg = await renderSnapshot(
            VehicleView(publisher: publisher, palette: nightLime)
                .environmentObject(session),
            colorScheme: .dark,
            name: "03_vehicle_health_night"
        )
        assertNonBlank(vehImg, label: "Vehicle view")

        // 4. Trips Archive & Hero Card
        let tripsImg = await renderSnapshot(
            TripsView(tripRepository: repo, replayController: replay, palette: nightLime)
                .environmentObject(session),
            colorScheme: .dark,
            name: "04_trips_night"
        )
        assertNonBlank(tripsImg, label: "Trips view")

        // 5. Trip Detail & Breakpoint Replay Inspector
        let replayDetailImg = await renderSnapshot(
            NavigationStack {
                TripDetailAndReplayView(
                    manifest: manifest,
                    tripRepository: repo,
                    replayController: replay,
                    palette: nightLime
                )
                .environmentObject(session)
            },
            colorScheme: .dark,
            name: "05_trip_replay_night"
        )
        assertNonBlank(replayDetailImg, label: "Replay detail view")

        // 6. Settings (Night/Day preview + 6-Signal Orbit + Storage Segmented Bar + AJ Monogram)
        let settingsImg = await renderSnapshot(
            SettingsView(tripRepository: repo, metricKitObserver: metricKit, palette: nightLime)
                .environmentObject(session),
            colorScheme: .dark,
            name: "06_settings_night"
        )
        assertNonBlank(settingsImg, label: "Settings view")

        // 7. Connection Radar & Adapter Discovery Sheet
        let connImg = await renderSnapshot(
            ConnectionSheetView(bleManager: ble, tripRepository: repo, palette: nightLime)
                .environmentObject(session),
            colorScheme: .dark,
            name: "07_connection_sheet_night"
        )
        assertNonBlank(connImg, label: "Connection sheet")
    }

    private func renderSnapshot<V: View>(
        _ view: V,
        colorScheme: ColorScheme,
        name: String
    ) async -> UIImage {
        let size = CGSize(width: 393, height: 852)
        let groundUIColor: UIColor = (colorScheme == .dark)
            ? .black
            : UIColor(red: 231.0 / 255.0, green: 232.0 / 255.0, blue: 234.0 / 255.0, alpha: 1.0)
        let host = UIHostingController(rootView: view.preferredColorScheme(colorScheme))
        host.overrideUserInterfaceStyle = (colorScheme == .dark ? .dark : .light)
        host.view.backgroundColor = groundUIColor

        let window: UIWindow
        if let activeScene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: activeScene)
            window.frame = CGRect(origin: .zero, size: size)
        } else {
            window = UIWindow(frame: CGRect(origin: .zero, size: size))
        }
        window.backgroundColor = groundUIColor
        window.rootViewController = host
        window.makeKeyAndVisible()

        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        // Let .aldrinRise animations & async tasks settle cleanly without blocking cooperative concurrency
        try? await Task.sleep(nanoseconds: 650_000_000)
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }

        window.isHidden = true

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

    private func assertNonBlank(_ image: UIImage, label: String) {
        XCTAssertEqual(image.size.width, 393, accuracy: 1, "\(label) width mismatch")
        XCTAssertEqual(image.size.height, 852, accuracy: 1, "\(label) height mismatch")
        guard let cg = image.cgImage else {
            XCTFail("\(label) missing CGImage")
            return
        }
        XCTAssertGreaterThan(cg.width, 700)
        XCTAssertGreaterThan(cg.height, 1600)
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
            XCTAssertLessThan(lum, 0.15, "\(label) expected true dark background, got lum=\(lum) rgb=\(pixel)")
        } else {
            XCTAssertGreaterThan(lum, 0.70, "\(label) expected bright Day ground, got lum=\(lum) rgb=\(pixel)")
        }
    }
}
