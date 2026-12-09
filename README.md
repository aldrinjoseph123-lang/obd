# PulseOBD for iOS (Modernized Architecture)

Native SwiftUI iOS application for BLE ELM327 vehicle telemetry, continuous trip diagnostics recording, offline breakpoint replay, and interactive 3D Hyundai Elantra N visualization.

## Architecture Overview
- **Unified Transport Contract (`PulseOBD/Core/OBDProtocol/OBDTransport.swift`):** `LiveBLETransport`, `SimulatorTransport`, and `ReplayTransport` share a single `ELM327Client` → `CANFrameParser` → `PIDDecoder` → `FormulaEvaluator` → `TelemetryEngine` pipeline.
- **Trip Recording & Diagnostics Engine (`PulseOBD/TripRecording/` & `PulseOBD/Infrastructure/Persistence/`):**
  - Captures raw BLE/transport bytes (`raw_capture.bin`), ELM327 command/response exchanges, decoded telemetry samples, and diagnostic events continuously into per-trip folders (`Trips/Trip_<id>/`) using a serialized SQLite writer (`telemetry.sqlite`) + SHA-256 integrity validation (`integrity.json`).
  - Recovers interrupted recordings on startup, protects the latest completed trip from retention cleanup, and keeps failed connection attempts in a separate diagnostic log (`last_connection_attempt.json`).
- **Offline Diagnostics & Breakpoint Replay (`PulseOBD/Replay/` & `PulseOBD/Features/Diagnostics/`):**
  - Inspect telemetry graphs, raw hex/ASCII frames, and diagnostic errors offline.
  - Replay trips at `1×`/`2×`/`5×` or step-by-step with breakpoint-on-failure pausing, and export complete diagnostic bundles via iOS Share Sheet.
- **Native 4-Tab iOS Experience (`PulseOBD/Features/`):**
  - **Dashboard:** Coalesced ~12 Hz adaptive gauge grid, connection pill, active recording badge, and 3D Elantra N viewer (`elantra_n.glb`).
  - **Trips:** Last Recorded Trip card, Last Connection Attempt card, and trip history.
  - **Vehicle:** Elantra N profile, Mode 22 PID pack, Standard OBD-II PIDs, Custom PID editor/tester, DTC scanner, and alerts.
  - **Settings:** BLE state restoration & AccessorySetupKit status, storage retention manager, MetricKit summary, themes, units, and JSON backup/restore.
- **Automated Tests (`Tests/`):** Unit tests (`FormulaAndParserTests`), storage/crash recovery integration tests (`TripStorageRecoveryTests`), and end-to-end replay tests (`ReplayPipelineTests`).
