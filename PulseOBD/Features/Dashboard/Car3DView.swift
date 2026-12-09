import SwiftUI
import SceneKit
import UIKit

struct Car3DView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    @State private var scene: SCNScene?
    @State private var loadError: String?
    @State private var manualStatus = CarStatus()
    @State private var useLiveCarStatus = true

    private var effectiveStatus: CarStatus {
        useLiveCarStatus ? publisher.snapshot.carStatus : manualStatus
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    if let scene {
                        ElantraSceneView(scene: scene, carStatus: effectiveStatus)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else if let loadError {
                        ContentUnavailableFallback(message: loadError)
                    } else {
                        ProgressView("Loading 2024 Elantra N…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    HStack(spacing: 8) {
                        overlayPill("RPM", formatValue("01:0C"), .cyan)
                        overlayPill("BOOST", formatWithUnit("derived:boost"), .red)
                        overlayPill("OIL", formatWithUnit("C:n_oil"), .orange)
                    }
                    .padding(12)
                }
                .frame(minHeight: 280)
                .padding(.horizontal)

                Toggle("Drive lamps & brakes from live telemetry", isOn: $useLiveCarStatus)
                    .padding(.horizontal)

                if !useLiveCarStatus {
                    List {
                        Section("Panels & Lighting Preview") {
                            Toggle("Front Left Door", isOn: $manualStatus.doorFL)
                            Toggle("Front Right Door", isOn: $manualStatus.doorFR)
                            Toggle("Hood", isOn: $manualStatus.hood)
                            Toggle("Trunk / Boot", isOn: $manualStatus.trunk)
                            Toggle("Headlamps", isOn: $manualStatus.lowBeam)
                            Toggle("Brake Lights", isOn: $manualStatus.brake)
                            Toggle("Handbrake Ring", isOn: $manualStatus.handbrake)
                        }
                    }
                } else {
                    Spacer()
                }
            }
            .background(PulseSurface.groupedBackground)
            .navigationTitle("3D Elantra N")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if scene == nil && loadError == nil {
                    loadCarModel()
                }
            }
        }
    }

    private func overlayPill(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func formatValue(_ id: String) -> String {
        guard let s = session.sensor(for: id) else { return "—" }
        return s.formatValue(publisher.snapshot.values[id], unitSystem: session.config.unitSystem)
    }

    private func formatWithUnit(_ id: String) -> String {
        guard let s = session.sensor(for: id) else { return "—" }
        let val = s.formatValue(publisher.snapshot.values[id], unitSystem: session.config.unitSystem)
        return val == "—" ? "—" : "\(val) \(s.displayUnit(session.config.unitSystem))"
    }

    private func loadCarModel() {
        do {
            let loaded = try GLBSceneLoader.loadScene(named: "elantra_n")
            setupStudioLighting(on: loaded)
            self.scene = loaded
        } catch {
            self.loadError = error.localizedDescription
        }
    }

    private func setupStudioLighting(on scene: SCNScene) {
        scene.background.contents = UIColor.secondarySystemBackground
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1300
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 850
        rimLight.light?.color = UIColor(red: 0.75, green: 0.9, blue: 1.0, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 5, -Float.pi * 0.75, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 520
        scene.rootNode.addChildNode(ambient)

        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 38
        cam.position = SCNVector3(3.4, 1.45, 4.1)
        cam.look(at: SCNVector3(0, 0.45, 0))
        scene.rootNode.addChildNode(cam)
    }
}

private struct ContentUnavailableFallback: View {
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "car.fill")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PulseSurface.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct ElantraSceneView: UIViewRepresentable {
    let scene: SCNScene
    let carStatus: CarStatus

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.maximumVerticalAngle = 75
        view.defaultCameraController.minimumVerticalAngle = 4
        applyStatus(carStatus, to: scene)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        applyStatus(carStatus, to: scene)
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
