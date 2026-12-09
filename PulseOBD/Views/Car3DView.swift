import SwiftUI
import SceneKit

struct Car3DView: View {
    @EnvironmentObject private var store: AppStore
    @State private var scene: SCNScene?
    @State private var loadError: String?
    @State private var showControlsSheet = false

    private var theme: DriveTheme { store.config.theme.driveTheme }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [theme.backgroundTop, theme.backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                headerBar

                ZStack(alignment: .bottomLeading) {
                    if let scene {
                        ElantraSceneView(scene: scene, carStatus: store.carStatus)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(theme.glassBorder, lineWidth: 1)
                            )
                    } else if let loadError {
                        VStack(spacing: 10) {
                            Image(systemName: "car.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(theme.primaryAccent)
                            Text(loadError)
                                .font(.urbanist(14, weight: .medium))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.glassFill, in: RoundedRectangle(cornerRadius: 22))
                    } else {
                        ProgressView("Loading the car…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    liveOverlayPills
                        .padding(14)
                }
                .padding(.horizontal, 16)

                quickStatusBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
        .task {
            if scene == nil && loadError == nil {
                loadCarModel()
            }
        }
        .sheet(isPresented: $showControlsSheet) {
            CarStatusControlsSheet()
                .environmentObject(store)
                .presentationDetents([.medium])
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("2024 Elantra N")
                    .font(.urbanist(22, weight: .bold))
                    .foregroundStyle(.white)
                Text("Drag to orbit · pinch to zoom · double-tap to reset")
                    .font(.urbanist(12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            Spacer()
            Button {
                showControlsSheet = true
            } label: {
                Label("Panels & Lamps", systemImage: "slider.horizontal.3")
                    .font(.urbanist(13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.primaryAccent.opacity(0.22), in: Capsule())
                    .overlay(Capsule().stroke(theme.primaryAccent.opacity(0.5), lineWidth: 1))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var liveOverlayPills: some View {
        HStack(spacing: 8) {
            statusPill(title: "RPM", value: formatted("01:0C"), accent: theme.primaryAccent)
            statusPill(title: "BOOST", value: formattedWithUnit("derived:boost"), accent: theme.secondaryAccent)
            statusPill(title: "OIL", value: formattedWithUnit("C:n_oil"), accent: .orange)
        }
    }

    private func statusPill(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.urbanist(10, weight: .bold))
                .foregroundStyle(accent)
            Text(value)
                .font(.urbanist(14, weight: .bold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }

    private var quickStatusBar: some View {
        HStack(spacing: 10) {
            badgeItem(label: "PARK", active: store.carStatus.parked, color: theme.primaryAccent)
            badgeItem(label: "BRAKE", active: store.carStatus.brake, color: .red)
            badgeItem(label: "HOLD", active: store.carStatus.handbrake, color: .orange)
            badgeItem(label: "LAMPS", active: store.carStatus.headLamps || store.carStatus.lowBeam, color: .cyan)
            badgeItem(label: "HAZARD", active: store.carStatus.hazard, color: .yellow)
        }
    }

    private func badgeItem(label: String, active: Bool, color: Color) -> some View {
        Text(label)
            .font(.urbanist(11, weight: .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(active ? color.opacity(0.28) : theme.glassFill, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(active ? color : theme.glassBorder, lineWidth: 1)
            )
            .foregroundStyle(active ? Color.white : Color.white.opacity(0.45))
    }

    private func formatted(_ id: String) -> String {
        guard let s = store.sensor(for: id) else { return "—" }
        return s.formatValue(store.values[id], unitSystem: store.config.unitSystem)
    }

    private func formattedWithUnit(_ id: String) -> String {
        guard let s = store.sensor(for: id) else { return "—" }
        let val = s.formatValue(store.values[id], unitSystem: store.config.unitSystem)
        return val == "—" ? "—" : "\(val) \(s.displayUnit(store.config.unitSystem))"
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
        scene.background.contents = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 1300
        keyLight.light?.castsShadow = true
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 4, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 850
        rimLight.light?.color = UIColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 1.0)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 5, -Float.pi * 0.75, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 520
        ambient.light?.color = UIColor(white: 0.9, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let cameraNode = SCNNode()
        cameraNode.name = "mainCamera"
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 38
        cameraNode.camera?.zNear = 0.05
        cameraNode.camera?.zFar = 100
        cameraNode.position = SCNVector3(3.4, 1.45, 4.1)
        cameraNode.look(at: SCNVector3(0, 0.45, 0))
        scene.rootNode.addChildNode(cameraNode)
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
        view.backgroundColor = .clear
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
        let root = scene.rootNode
        // Toggle ghost overlays vs solid panels
        root.enumerateChildNodes { node, _ in
            guard let name = node.name else { return }
            switch name {
            case "ghost:door_fl": node.isHidden = !(status.doorFL ?? false)
            case "ghost:door_fr": node.isHidden = !(status.doorFR ?? false)
            case "ghost:door_rl": node.isHidden = !(status.doorRL ?? false)
            case "ghost:door_rr": node.isHidden = !(status.doorRR ?? false)
            case "ghost:boot": node.isHidden = !(status.trunk ?? false)
            case "ghost:hood": node.isHidden = !(status.hood ?? false)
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

private struct CarStatusControlsSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Doors & Panels (3D Highlight)") {
                    Toggle("Front Left Door", isOn: Binding(
                        get: { store.carStatus.doorFL ?? false },
                        set: { store.carStatus.doorFL = $0 }
                    ))
                    Toggle("Front Right Door", isOn: Binding(
                        get: { store.carStatus.doorFR ?? false },
                        set: { store.carStatus.doorFR = $0 }
                    ))
                    Toggle("Rear Left Door", isOn: Binding(
                        get: { store.carStatus.doorRL ?? false },
                        set: { store.carStatus.doorRL = $0 }
                    ))
                    Toggle("Rear Right Door", isOn: Binding(
                        get: { store.carStatus.doorRR ?? false },
                        set: { store.carStatus.doorRR = $0 }
                    ))
                    Toggle("Hood", isOn: Binding(
                        get: { store.carStatus.hood ?? false },
                        set: { store.carStatus.hood = $0 }
                    ))
                    Toggle("Trunk / Boot", isOn: Binding(
                        get: { store.carStatus.trunk ?? false },
                        set: { store.carStatus.trunk = $0 }
                    ))
                }

                Section("Lighting & Brakes") {
                    Toggle("Headlamps / Low Beam", isOn: $store.carStatus.lowBeam)
                    Toggle("High Beam", isOn: $store.carStatus.highBeam)
                    Toggle("Brake Lights", isOn: $store.carStatus.brake)
                    Toggle("Handbrake Ring", isOn: $store.carStatus.handbrake)
                    Toggle("Hazards", isOn: $store.carStatus.hazard)
                }
            }
            .navigationTitle("Elantra N Status")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
