# PulseOBD for iOS

Native SwiftUI recreation of **PulseOBD** (`com.pulseobd.app`, `1.0-test25`) for iOS 16+ using **CoreBluetooth (BLE)**, **SceneKit**, and the assets/PID definitions recovered from `PulseOBD-test25.apk`.

## What's Included
- **CoreBluetooth BLE ELM327 Engine** (`PulseOBD/OBD/BLEOBDManager.swift`): Scans and connects to BLE ELM327 adapters (`18F0` / `vLinker`, `FFF0`, `FFE0` / `IOS-Vlink`, `AE30`, ISSC, Nordic UART, or auto-discovered serial GATT). Supports CAN multi-PID batching (up to 6 PIDs per request), ISO-TP multi-frame reassembly, Mode `03`/`07`/`04` DTC scanning/clearing, and an interactive **Demo Mode**.
- **Standard OBD-II + Hyundai Elantra N Mode 22 Pack** (`PulseOBD/Models/OBDPid.swift` & `FormulaEvaluator.swift`): Includes standard SAE Mode 01 sensors, derived Boost (`MAP - Baro`), and Mode 22 Elantra N PIDs (`C:n_oil`, `C:n_tp`, `C:n_wgp`, `C:n_kr`, `C:n_iat`, `C:n_dct1`, `C:n_dct2`, `C:n_gear`) plus a custom PID & formula editor (`A..Z`, `AA..BZ`, `signed16()`, `bit()`, etc.).
- **Multi-Page Dashboard & Shift Light** (`PulseOBD/Views/DashboardView.swift`, `GaugeWidgetView.swift`, `RootTabView.swift`): Configurable pages (`N Track`, `Air & Boost`, `Street`), 5 widget styles (`Hero Arc`, `Radial Arc`, `Bar Gauge`, `Digital KPI`, `Sparkline`), top LED shift-light bar, themes, live multi-sensor graph, trips, and alerts.
- **3D Elantra N Viewer** (`PulseOBD/Views/Car3DView.swift` & `GLBSceneLoader.swift`): Zero-dependency SceneKit loader rendering `elantra_n.glb` with interactive orbit controls and door/hood/trunk/lamp/handbrake overlays.

## Building & Installing on iPhone

### Option A: Build `.ipa` in GitHub Actions (No Xcode Needed)
1. Push this folder to a GitHub repository.
2. Open the **Actions** tab on GitHub and run **Build PulseOBD iOS (.ipa)** (or push to `main`).
3. Download the **`PulseOBD-unsigned-ipa`** artifact (`PulseOBD-unsigned.ipa`).
4. On your Mac (or Windows), sideload and sign `PulseOBD-unsigned.ipa` onto your iPhone using **Sideloadly** or **AltStore** with your Apple ID.
   *(On iOS, go to **Settings → General → VPN & Device Management** to trust your Apple ID certificate.)*

### Option B: Build Locally on Your Mac with Xcode
1. Install **Xcode** from the Mac App Store, then install XcodeGen (`brew install xcodegen`).
2. Inside this folder run:
   ```bash
   xcodegen generate
   open PulseOBD.xcodeproj
   ```
3. In Xcode, select the **PulseOBD** target → **Signing & Capabilities** → pick your Apple ID team, connect your iPhone, and press **Run (⌘R)**.

## Attributions
- **3D Car Model:** *2024 Hyundai Elantra N* by Ddiaz Design (`sketchfab.com/ddiaz-design`), CC BY-NC-SA 4.0, extracted from `PulseOBD-test25.apk`.
- **Hyundai Mode 22 PIDs:** Adapted from the OBDb community project (CC-BY-SA-4.0).
- **Font:** Urbanist (SIL Open Font License 1.1).
