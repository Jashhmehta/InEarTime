import CoreBluetooth
import EarCore
import Foundation
import OSLog

/// Listens for the AirPods' Bluetooth broadcasts.
///
/// Nothing connects or pairs here: `scanForPeripherals` just overhears the
/// advertisements every nearby device shouts, and we keep the ones that are
/// Jash's AirPods and strong enough to be in the same room.
@MainActor
@Observable
final class BluetoothScanner: NSObject {
    enum Status: Equatable {
        case idle
        case scanning
        case poweredOff
        case unauthorized
        case unsupported

        var isScanning: Bool { self == .scanning }

        var message: String? {
            switch self {
            case .idle:         "Starting Bluetooth…"
            case .scanning:     nil
            case .poweredOff:   "Bluetooth is off."
            case .unauthorized: "InEarTime needs Bluetooth access. Open System Settings > Privacy & Security > Bluetooth and switch InEarTime on."
            case .unsupported:  "This Mac has no usable Bluetooth."
            }
        }
    }

    private(set) var status: Status = .idle

    /// Called on the main actor for every advertisement that passes the model
    /// and signal-strength filters.
    var onAdvertisement: ((AirPodsAdvertisement) -> Void)?

    private var central: CBCentralManager?

    func start() {
        guard central == nil else { return }
        // Passing `queue: nil` means delegate callbacks arrive on the main
        // dispatch queue, which is what lets them hop onto the main actor below
        // without any thread juggling.
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        central?.stopScan()
        central = nil
        status = .idle
    }

    private func beginScan(_ central: CBCentralManager) {
        // `AllowDuplicates` is essential: without it CoreBluetooth reports each
        // device once, and we need the repeats to see the state change.
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        status = .scanning
        EarLog.bluetooth.info("scanning started")
    }
}

// The delegate methods are `nonisolated` because CoreBluetooth declares them
// that way, but with `queue: nil` they really do run on the main queue, so
// `assumeIsolated` is accurate rather than a guess. Only Sendable values may
// cross into it, so anything read off a CoreBluetooth object is pulled out
// first and the packet is parsed here, where the parser is a pure function.
extension BluetoothScanner: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            EarLog.bluetooth.info("central state \(state.rawValue, privacy: .public)")
            switch state {
            case .poweredOn:
                if let central = self.central { beginScan(central) }
            case .poweredOff:   status = .poweredOff
            case .unauthorized: status = .unauthorized
            case .unsupported:  status = .unsupported
            default:            status = .idle
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              let advert = AdvertisementParser.parse(manufacturerData: data,
                                                    rssi: RSSI.intValue)
        else { return }
        MainActor.assumeIsolated {
            onAdvertisement?(advert)
        }
    }
}
