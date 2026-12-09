import SwiftUI
import CoreBluetooth

// MARK: - Point d'entrée de l'app
@main
struct DolphyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// MARK: - Modèle d'un appareil BLE
struct DiscoveredDevice: Identifiable {
    let id: UUID
    let name: String
    var rssi: Int
    var lastSeen: Date
}

// MARK: - Logique CoreBluetooth
@Observable
final class BLEScannerViewModel: NSObject {
    var devices: [DiscoveredDevice] = []
    var isScanning = false
    var bluetoothStateText = "Initialisation..."

    private var centralManager: CBCentralManager?
    private var devicesByID: [UUID: DiscoveredDevice] = [:]

    override init() {
        super.init()
        centralManager = CBCentralManager(
            delegate: self,
            queue: DispatchQueue(label: "dolphy.ble.scanner")
        )
    }

    func startScan() {
        guard let manager = centralManager, manager.state == .poweredOn else { return }
        devicesByID.removeAll()
        devices = []
        isScanning = true
        manager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func stopScan() {
        centralManager?.stopScan()
        isScanning = false
    }

    private func refreshSortedDevices() {
        devices = devicesByID.values.sorted { $0.rssi > $1.rssi }
    }
}

extension BLEScannerViewModel: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let stateLabel: String
        switch central.state {
        case .poweredOn:
            stateLabel = "Bluetooth actif"
        case .poweredOff:
            stateLabel = "Bluetooth désactivé"
            isScanning = false
        case .unauthorized:
            stateLabel = "Accès Bluetooth refusé"
            isScanning = false
        case .unsupported:
            stateLabel = "BLE non supporté"
            isScanning = false
        case .resetting:
            stateLabel = "Réinitialisation..."
            isScanning = false
        case .unknown:
            stateLabel = "État inconnu"
            isScanning = false
        @unknown default:
            stateLabel = "État non géré"
            isScanning = false
        }

        Task { @MainActor in
            self.bluetoothStateText = stateLabel
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssiValue = RSSI.intValue
        guard rssiValue != 127 else { return }

        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let deviceName = advName ?? peripheral.name ?? "Périphérique inconnu"
        let id = peripheral.identifier
        let now = Date()

        Task { @MainActor in
            if var existing = self.devicesByID[id] {
                existing.rssi = rssiValue
                existing.lastSeen = now
                self.devicesByID[id] = existing
            } else {
                self.devicesByID[id] = DiscoveredDevice(
                    id: id,
                    name: deviceName,
                    rssi: rssiValue,
                    lastSeen: now
                )
            }
            self.refreshSortedDevices()
        }
    }
}

// MARK: - Interface SwiftUI
struct ContentView: View {
    @State private var scanner = BLEScannerViewModel()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text(scanner.bluetoothStateText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(scanner.devices.count) détectés")
                            .font(.subheadline.monospacedDigit())
                    }

                    Button(action: toggleScan) {
                        Label(
                            scanner.isScanning ? "Arrêter le scan" : "Lancer le scan BLE",
                            systemImage: scanner.isScanning ? "stop.fill" : "antenna.radiowaves.left.and.right"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Section("Périphériques (RSSI en dBm)") {
                    ForEach(scanner.devices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.headline)
                                Text(device.id.uuidString)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("\(device.rssi) dBm")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(colorForRSSI(device.rssi))
                        }
                    }
                }
            }
            .navigationTitle("Dolphy BLE")
        }
    }

    private func toggleScan() {
        if scanner.isScanning {
            scanner.stopScan()
        } else {
            scanner.startScan()
        }
    }

    private func colorForRSSI(_ rssi: Int) -> Color {
        switch rssi {
        case (-60)...0:
            return .green
        case (-80)..<(-60):
            return .orange
        default:
            return .red
        }
    }
} 