import SwiftUI
import SceneKit
import UIKit

struct Car3DView: View {
    enum RenderMode: String, CaseIterable, Identifiable {
        case model3D = "3D"
        case photo = "Photo"
        var id: String { rawValue }
    }

    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @Environment(\.dismiss) private var dismiss
    let palette: DCFPalette

    @State private var renderMode: RenderMode = .model3D
    @State private var scene: SCNScene?
    @State private var backingSnapshot: UIImage?
    @State private var loadError: String?

    private var isLive: Bool { session.lifecycleState.isLiveOrSimulated }
    private var status: CarStatus { publisher.snapshot.carStatus }

    private let gridCols = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ZStack {
            PulseModeBackdrop(
                mode: session.config.theme.activeDriveMode,
                isDark: palette.isDark,
                elantraNBranding: session.config.theme.isElantraNBrandingEnabled
            )

            VStack(spacing: 0) {
                // Top Header (`[←] Vehicle status / Not connected   [3D | Photo]`)
                HStack(spacing: 12) {
                    Button {
                        AldrinHaptics.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vehicle status")
                            .font(DCFTypography.urbanist(18, weight: .regular))
                            .foregroundStyle(palette.ink)
                        Text(isLive ? "Live ECU telemetry" : "Not connected")
                            .font(DCFTypography.urbanist(12, weight: .regular))
                            .foregroundStyle(palette.ink2)
                    }

                    Spacer()

                    HStack(spacing: 2) {
                        ForEach(RenderMode.allCases) { mode in
                            let active = renderMode == mode
                            Button {
                                AldrinHaptics.tap()
                                renderMode = mode
                            } label: {
                                Text(mode.rawValue)
                                    .font(DCFTypography.urbanist(13, weight: .medium))
                                    .foregroundStyle(active ? palette.onAction : palette.ink2)
                                    .padding(.horizontal, 14)
                                    .frame(height: 32)
                                    .background(Capsule().fill(active ? palette.action : Color.clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(palette.glassFill))
                    .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.9))
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer(minLength: 10)

                // Center Car Stage with concentric halo rings + `No live data` pill
                ZStack {
                    if renderMode == .model3D {
                        TurntableRingsOverlay(accent: palette.accent, isDark: palette.isDark)
                            .frame(height: 220)
                    }

                    if let scene {
                        ZStack {
                            if let backingSnapshot {
                                Image(uiImage: backingSnapshot)
                                    .resizable()
                                    .scaledToFit()
                                    .opacity(renderMode == .photo ? 1.0 : 0.001)
                            }

                            if renderMode == .model3D {
                                ElantraSceneView(
                                    scene: scene,
                                    carStatus: status,
                                    isPhotoAngle: false,
                                    onSnapshotCaptured: { img in
                                        if backingSnapshot == nil {
                                            backingSnapshot = img
                                        }
                                    }
                                )
                            }
                        }
                        .frame(height: 270)
                    } else if let loadError {
                        DCFWarningCard(
                            isCritical: false,
                            cause: "Car model unavailable",
                            impact: loadError,
                            actionTitle: nil,
                            palette: palette
                        )
                        .padding(.horizontal, 24)
                    } else {
                        ZStack {
                            ElantraNSideArtwork(
                                accentColor: palette.accent,
                                inkColor: palette.ink,
                                showLiveryStripe: false
                            )
                            .padding(.horizontal, 48)
                            .opacity(0.65)
                            ProgressView()
                                .tint(palette.ink2)
                        }
                        .frame(height: 270)
                    }
                }

                Text(isLive ? "ECU body status active" : "No live data")
                    .font(DCFTypography.urbanist(12, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(palette.isDark ? Color.black.opacity(0.60) : Color.white.opacity(0.80)))
                    .overlay(Capsule().stroke(palette.glassEdge, lineWidth: 0.8))
                    .padding(.top, 8)

                Spacer(minLength: 14)

                // Bottom 2x4 Body/Chassis Telemetry Matrix
                LazyVGrid(columns: gridCols, spacing: 10) {
                    bodyCard("HEADLIGHTS", value: isLive ? headlightsText : "—")
                    bodyCard("INDICATORS", value: isLive ? indicatorsText : "—")
                    bodyCard("BRAKE PEDAL", value: isLive ? (status.brake ? "Pressed" : "Released") : "—")
                    bodyCard("HANDBRAKE", value: isLive ? (status.handbrake ? "Engaged" : "Off") : "—")
                    bodyCard("DOORS", value: isLive ? doorsText : "—")
                    bodyCard("TRUNK", value: isLive ? (status.trunk ? "Open" : "Closed") : "—")
                    bodyCard("HOOD", value: isLive ? (status.hood ? "Open" : "Closed") : "—")
                    bodyCard("TYRES FL · FR · RL · RR", value: isLive ? "35 · 35 · 34 · 34" : "—")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if scene == nil && loadError == nil {
                loadCarModel()
            }
        }
    }

    private func bodyCard(_ title: String, value: String) -> some View {
        PulseGlassCard(palette: palette, cornerRadius: 14, padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(DCFTypography.urbanist(10.5, weight: .medium))
                    .tracking(0.8)
                    .foregroundStyle(palette.ink3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(value)
                    .font(DCFTypography.urbanist(14, weight: .regular))
                    .foregroundStyle(value == "—" ? palette.ink3 : palette.ink)
                    .lineLimit(1)
            }
        }
    }

    private var headlightsText: String {
        if status.highBeam { return "High beam" }
        if status.lowBeam || status.headLamps { return "Low beam" }
        return "Off"
    }

    private var indicatorsText: String {
        if status.hazard { return "Hazard" }
        if status.turnL { return "Left" }
        if status.turnR { return "Right" }
        return "Off"
    }

    private var doorsText: String {
        let openCount = [status.doorFL, status.doorFR, status.doorRL, status.doorRR].filter { $0 }.count
        return openCount == 0 ? "All closed" : "\(openCount) open"
    }

    private func loadCarModel() {
        Task {
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let s = try GLBSceneLoader.loadScene(named: "elantra_n")
                    // Normalize scale & center so camera frames the model cleanly regardless of source units
                    let wrapper = SCNNode()
                    for child in s.rootNode.childNodes {
                        child.removeFromParentNode()
                        wrapper.addChildNode(child)
                    }
                    let (bMin, bMax) = wrapper.boundingBox
                    let extentX = bMax.x - bMin.x
                    let extentY = bMax.y - bMin.y
                    let extentZ = bMax.z - bMin.z
                    let maxDim = max(0.001, max(extentX, max(extentY, extentZ)))
                    let targetSize: Float = 3.6
                    let scaleFactor = targetSize / maxDim
                    let cx = (bMin.x + bMax.x) * 0.5
                    let cy = bMin.y
                    let cz = (bMin.z + bMax.z) * 0.5
                    wrapper.scale = SCNVector3(scaleFactor, scaleFactor, scaleFactor)
                    wrapper.position = SCNVector3(-cx * scaleFactor, -cy * scaleFactor, -cz * scaleFactor)
                    s.rootNode.addChildNode(wrapper)
                    return s
                }.value
                setupStudioLighting(on: loaded)
                self.scene = loaded
                let renderer = SCNRenderer(device: nil, options: nil)
                renderer.scene = loaded
                renderer.autoenablesDefaultLighting = false
                if let cam = loaded.rootNode.childNode(withName: "studioCam", recursively: false) {
                    cam.position = SCNVector3(3.1, 1.15, 3.6)
                    cam.look(at: SCNVector3(0, 0.42, 0))
                    renderer.pointOfView = cam
                }
                let snap = await MainActor.run {
                    renderer.snapshot(atTime: 0, with: CGSize(width: 720, height: 500), antialiasingMode: .multisampling4X)
                }
                self.backingSnapshot = snap
            } catch {
                self.loadError = error.localizedDescription
            }
        }
    }

    private func setupStudioLighting(on scene: SCNScene) {
        scene.background.contents = UIColor.clear
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1350
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 880
        rimLight.light?.color = UIColor(red: 0.78, green: 0.88, blue: 1.0, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 5, -Float.pi * 0.75, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 600
        scene.rootNode.addChildNode(ambient)

        let cam = SCNNode()
        cam.name = "studioCam"
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 34
        cam.position = SCNVector3(0.0, 1.05, 4.4)
        cam.look(at: SCNVector3(0, 0.42, 0))
        scene.rootNode.addChildNode(cam)
    }
}

private struct TurntableRingsOverlay: View {
    let accent: Color
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            for scale in [0.94, 0.74] {
                let rw = w * scale
                let rh = h * 0.48 * scale
                let rect = CGRect(x: (w - rw) / 2, y: h * 0.60 - rh / 2, width: rw, height: rh)
                ctx.stroke(
                    Path(ellipseIn: rect),
                    with: .color(accent.opacity(isDark ? 0.25 : 0.30)),
                    lineWidth: 1.0
                )
            }
        }
    }
}

private struct ElantraSceneView: UIViewRepresentable {
    let scene: SCNScene
    let carStatus: CarStatus
    let isPhotoAngle: Bool
    var onSnapshotCaptured: ((UIImage) -> Void)? = nil

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 393, height: 270))
        view.scene = scene
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = !isPhotoAngle
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.maximumVerticalAngle = 75
        view.defaultCameraController.minimumVerticalAngle = 4
        applyCamera(isPhoto: isPhotoAngle, to: scene, view: view)
        applyStatus(carStatus, to: scene)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onSnapshotCaptured?(view.snapshot())
        }
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        uiView.allowsCameraControl = !isPhotoAngle
        applyCamera(isPhoto: isPhotoAngle, to: scene, view: uiView)
        applyStatus(carStatus, to: scene)
    }

    private func applyCamera(isPhoto: Bool, to scene: SCNScene, view: SCNView) {
        guard let cam = scene.rootNode.childNode(withName: "studioCam", recursively: false) else { return }
        if isPhoto {
            cam.position = SCNVector3(3.1, 1.15, 3.6)
        } else {
            cam.position = SCNVector3(0.0, 1.0, 4.3)
        }
        cam.look(at: SCNVector3(0, 0.42, 0))
        view.pointOfView = cam
    }

    private func applyStatus(_ status: CarStatus, to scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            guard let name = node.name else { return }
            switch name {
            case "ghost:door_fl": node.isHidden = !status.doorFL
            case "ghost:door_fr": node.isHidden = !status.doorFR
            case "ghost:door_rl": node.isHidden = !status.doorRL
            case "ghost:door_rr": node.isHidden = !status.doorRR
            case "ghost:boot": node.isHidden = !status.trunk
            case "ghost:hood": node.isHidden = !status.hood
            case "ghost:head": node.isHidden = !(status.headLamps || status.lowBeam || status.highBeam)
            case "ghost:brake": node.isHidden = !status.brake
            case "ghost:ind_l": node.isHidden = !(status.turnL || status.hazard)
            case "ghost:ind_r": node.isHidden = !(status.turnR || status.hazard)
            case "on:handbrake": node.isHidden = !status.handbrake
            case "ghost:handbrake": node.isHidden = status.handbrake
            default: break
            }

            if let materials = node.geometry?.materials {
                for mat in materials {
                    switch mat.name {
                    case "lamp_brake", "lamp_brake_led":
                        mat.emission.contents = status.brake ? UIColor.red : UIColor.black
                    case "lamp_low":
                        mat.emission.contents = (status.lowBeam || status.headLamps) ? UIColor(white: 0.95, alpha: 1) : UIColor.black
                    case "lamp_high":
                        mat.emission.contents = status.highBeam ? UIColor.white : UIColor.black
                    case "lamp_ind_l":
                        mat.emission.contents = (status.turnL || status.hazard) ? UIColor.orange : UIColor.black
                    case "lamp_ind_r":
                        mat.emission.contents = (status.turnR || status.hazard) ? UIColor.orange : UIColor.black
                    default: break
                    }
                }
            }
        }
    }
}
