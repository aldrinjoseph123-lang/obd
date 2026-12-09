import SwiftUI
import SceneKit
import UIKit

struct Car3DView: View {
    @EnvironmentObject private var session: SessionManager
    @ObservedObject var publisher: TelemetryPublisher
    let palette: DCFPalette

    @State private var scene: SCNScene?
    @State private var loadError: String?
    @State private var manualStatus = CarStatus()
    @State private var useLiveCarStatus = true

    private var effectiveStatus: CarStatus {
        useLiveCarStatus ? publisher.snapshot.carStatus : manualStatus
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: DCFSpacing.sm) {
                ZStack(alignment: .bottomLeading) {
                    if let scene {
                        ElantraSceneView(scene: scene, carStatus: effectiveStatus)
                            .clipShape(RoundedRectangle(cornerRadius: DCFRadius.md, style: .continuous))
                    } else if let loadError {
                        DCFWarningCard(
                            isCritical: false,
                            cause: "Car model failed to load",
                            impact: loadError,
                            actionTitle: nil,
                            palette: palette
                        )
                    } else {
                        ProgressView("Loading 2024 Elantra N")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // D-02: Glass allowed on one hero overlay frame
                    HStack(spacing: DCFSpacing.xs) {
                        overlayMetric("Rpm", formatValue("01:0C"))
                        overlayMetric("Boost", formatWithUnit("derived:boost"))
                        overlayMetric("Oil", formatWithUnit("C:n_oil"))
                    }
                    .padding(DCFSpacing.sm)
                }
                .frame(minHeight: 280)
                .padding(.horizontal, DCFSpacing.outerMargin)

                Toggle("Drive lamps and brakes from telemetry", isOn: $useLiveCarStatus)
                    .font(DCFTypography.body)
                    .padding(.horizontal, DCFSpacing.outerMargin)

                if !useLiveCarStatus {
                    List {
                        Section("Panels and lighting") {
                            Toggle("Front left door", isOn: $manualStatus.doorFL)
                            Toggle("Front right door", isOn: $manualStatus.doorFR)
                            Toggle("Hood", isOn: $manualStatus.hood)
                            Toggle("Trunk", isOn: $manualStatus.trunk)
                            Toggle("Headlamps", isOn: $manualStatus.lowBeam)
                            Toggle("Brake lights", isOn: $manualStatus.brake)
                            Toggle("Handbrake ring", isOn: $manualStatus.handbrake)
                        }
                    }
                } else {
                    Spacer()
                }
            }
            .background(palette.bg)
            .navigationTitle("Elantra N")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if scene == nil && loadError == nil {
                    loadCarModel()
                }
            }
        }
    }

    private func overlayMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DCFTypography.label)
                .foregroundStyle(palette.ink2)
            Text(value)
                .font(DCFTypography.cardTitle)
                .monospacedDigit()
                .foregroundStyle(palette.ink)
        }
        .padding(.horizontal, DCFSpacing.sm)
        .padding(.vertical, DCFSpacing.xs)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DCFRadius.sm, style: .continuous)
                .stroke(palette.glassEdge, lineWidth: DCFRadius.borderWidth)
        )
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
        scene.background.contents = UIColor(palette.surface)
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
        rimLight.light?.color = UIColor(red: 0.78, green: 0.88, blue: 1.0, alpha: 1.0)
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
