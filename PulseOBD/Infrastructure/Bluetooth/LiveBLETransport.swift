import Foundation
import CoreBluetooth

#if canImport(AccessorySetupKit)
import AccessorySetupKit
#endif

enum AccessorySetupAvailability {
    static var statusSummary: String {
        if #available(iOS 18.0, *) {
            return "AccessorySetupKit SDK available (iOS 18+ / 26+ restoration-eligible when accessory picker profile is configured); CoreBluetooth GATT active."
        }
        return "iOS < 18: CoreBluetooth background restoration active."
    }
}

/// CoreBluetooth central transport with background state restoration (`CBCentralManagerOptionRestoreIdentifierKey`).
@MainActor
final class LiveBLEManager: NSObject, ObservableObject {
    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var discoveredAdapters: [DiscoveredAdapter] = []
    @Published private(set) var restoredPeripheralName: String?

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var activeTransport: LiveBLETransport?
    private var connectContinuation: CheckedContinuation<LiveBLETransport, Error>?
    private var attemptLogger: ((String, String) -> Void)?

    private let restoreIdentifier = "com.pulseobd.ios.central"

    override init() {
        super.init()
        centralManager = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: restoreIdentifier,
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )
    }

    func setAttemptLogger(_ logger: @escaping (String, String) -> Void) {
        self.attemptLogger = logger
    }

    func startScan() throws {
        guard bluetoothState == .poweredOn else {
            let reason = bluetoothState == .unauthorized
                ? "Bluetooth permission denied in iOS Settings"
                : "Turn on Bluetooth to scan for BLE OBD adapters"
            attemptLogger?("error", reason)
            throw OBDError.bluetoothUnavailable(reason)
        }
        discoveredAdapters.removeAll()
        peripheralsById.removeAll()
        attemptLogger?("info", "Scanning for BLE OBD adapters (OBDII, IOS-Vlink, vLinker)…")
        centralManager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        centralManager.stopScan()
    }

    func connect(to adapter: DiscoveredAdapter) async throws -> LiveBLETransport {
        guard let peripheral = peripheralsById[adapter.id] else {
            throw OBDError.adapterNotFound
        }
        centralManager.stopScan()
        attemptLogger?("info", "Connecting to \(adapter.name) (\(adapter.id.uuidString))…")

        let transport = LiveBLETransport(peripheral: peripheral, name: adapter.name) { [weak self] in
            Task { @MainActor in
                self?.centralManager.cancelPeripheralConnection(peripheral)
            }
        }
        activeTransport = transport
        peripheral.delegate = transport

        return try await withCheckedThrowingContinuation { cont in
            self.connectContinuation = cont
            transport.onGATTReady = { [weak self] result in
                Task { @MainActor in
                    guard let self, let pending = self.connectContinuation else { return }
                    self.connectContinuation = nil
                    switch result {
                    case .success:
                        self.attemptLogger?("info", "GATT serial characteristics ready for \(adapter.name)")
                        pending.resume(returning: transport)
                    case .failure(let error):
                        self.attemptLogger?("error", "GATT setup failed: \(error.localizedDescription)")
                        pending.resume(throwing: error)
                    }
                }
            }
            self.centralManager.connect(peripheral, options: nil)
        }
    }
}

extension LiveBLEManager: CBCentralManagerDelegate {
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        let firstName = restored.first?.name
        Task { @MainActor in
            for p in restored {
                self.peripheralsById[p.identifier] = p
            }
            self.restoredPeripheralName = firstName
            if let firstName {
                self.attemptLogger?("info", "CoreBluetooth restored peripheral state: \(firstName)")
            }
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.bluetoothState = central.state
            self.attemptLogger?("info", "Bluetooth state changed: \(central.state.rawValue)")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Unknown BLE Device"
        let upper = name.uppercased()
        let obdKeywords = ["OBD", "VLINK", "V-LINK", "VGATE", "VEEPEAK", "ELM", "CARISTA", "IOS-", "OBDLINK", "TONWON", "KONNWEI", "FIXD"]
        let likelyOBD = obdKeywords.contains { upper.contains($0) }

        Task { @MainActor in
            self.peripheralsById[peripheral.identifier] = peripheral
            let item = DiscoveredAdapter(
                id: peripheral.identifier,
                name: name,
                rssi: RSSI.intValue,
                isLikelyOBD: likelyOBD,
                lastSeen: Date()
            )
            if let idx = self.discoveredAdapters.firstIndex(where: { $0.id == item.id }) {
                self.discoveredAdapters[idx] = item
            } else {
                self.discoveredAdapters.append(item)
            }
            self.discoveredAdapters.sort {
                if $0.isLikelyOBD != $1.isLikelyOBD { return $0.isLikelyOBD }
                return $0.rssi > $1.rssi
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.attemptLogger?("info", "Connected to peripheral; discovering GATT services…")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Connection refused"
        Task { @MainActor in
            self.attemptLogger?("error", "Failed to connect: \(msg)")
            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume(throwing: OBDError.gattDiscoveryFailed(msg))
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "Peripheral disconnected"
        Task { @MainActor in
            self.attemptLogger?("warning", "Peripheral disconnected: \(msg)")
            self.activeTransport?.handleDisconnect(reason: msg)
            if let cont = self.connectContinuation {
                self.connectContinuation = nil
                cont.resume(throwing: OBDError.gattDiscoveryFailed(msg))
            }
        }
    }
}

/// Concrete CoreBluetooth `OBDTransport` preserving raw GATT writes and incoming notification bytes.
final class LiveBLETransport: NSObject, OBDTransport, @unchecked Sendable {
    let kind: TransportKind = .liveBLE
    private let peripheral: CBPeripheral
    private let name: String
    private let cancelAction: () -> Void

    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var continuation: AsyncStream<TransportByteFrame>.Continuation?
    var onGATTReady: ((Result<Void, Error>) -> Void)?

    private let preferredServiceUUIDs: [CBUUID] = [
        CBUUID(string: "18F0"),
        CBUUID(string: "FFF0"),
        CBUUID(string: "FFE0"),
        CBUUID(string: "AE30"),
        CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455"),
        CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCA9E5")
    ]

    private let preferredWriteUUIDs: Set<CBUUID> = [
        CBUUID(string: "2AF1"), CBUUID(string: "FFF2"), CBUUID(string: "FFE1"), CBUUID(string: "FFE2"),
        CBUUID(string: "AE01"), CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3"),
        CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCA9E5")
    ]

    private let preferredNotifyUUIDs: Set<CBUUID> = [
        CBUUID(string: "2AF0"), CBUUID(string: "FFF1"), CBUUID(string: "FFE1"),
        CBUUID(string: "AE02"), CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616"),
        CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCA9E5")
    ]

    let byteEvents: AsyncStream<TransportByteFrame>

    init(peripheral: CBPeripheral, name: String, cancelAction: @escaping () -> Void) {
        self.peripheral = peripheral
        self.name = name
        self.cancelAction = cancelAction
        var captured: AsyncStream<TransportByteFrame>.Continuation?
        self.byteEvents = AsyncStream { cont in
            captured = cont
        }
        self.continuation = captured
        super.init()
    }

    var adapterName: String {
        get async { name }
    }

    func write(_ data: Data) async throws {
        guard let writeChar = writeCharacteristic else {
            throw OBDError.notConnected
        }
        let writeType: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let maxLen = max(20, peripheral.maximumWriteValueLength(for: writeType))
        var offset = 0
        while offset < data.count {
            let end = min(offset + maxLen, data.count)
            let chunk = data.subdata(in: offset..<end)
            peripheral.writeValue(chunk, for: writeChar, type: writeType)
            offset = end
        }
    }

    func disconnect() async {
        cancelAction()
        continuation?.finish()
    }

    func handleDisconnect(reason: String) {
        continuation?.yield(TransportByteFrame(direction: .connectionEvent, payload: Data(reason.utf8), note: "Disconnected"))
        continuation?.finish()
    }
}

extension LiveBLETransport: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            onGATTReady?(.failure(OBDError.gattDiscoveryFailed(error.localizedDescription)))
            onGATTReady = nil
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            onGATTReady?(.failure(OBDError.gattDiscoveryFailed("No GATT services discovered")))
            onGATTReady = nil
            return
        }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let chars = service.characteristics else { return }
        let isPreferred = preferredServiceUUIDs.contains(service.uuid)

        for c in chars {
            let canNotify = c.properties.contains(.notify) || c.properties.contains(.indicate)
            let canWrite = c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse)
            if canNotify && (notifyCharacteristic == nil || preferredNotifyUUIDs.contains(c.uuid) || isPreferred) {
                notifyCharacteristic = c
            }
            if canWrite && (writeCharacteristic == nil || preferredWriteUUIDs.contains(c.uuid) || isPreferred) {
                writeCharacteristic = c
            }
        }

        if let notifyChar = notifyCharacteristic, writeCharacteristic != nil, let cb = onGATTReady {
            peripheral.setNotifyValue(true, for: notifyChar)
            continuation?.yield(TransportByteFrame(direction: .connectionEvent, payload: Data("GATT Ready".utf8), note: service.uuid.uuidString))
            onGATTReady = nil
            cb(.success(()))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        continuation?.yield(TransportByteFrame(direction: .incomingNotify, payload: data, note: characteristic.uuid.uuidString))
    }
}
