#!/usr/bin/env swift
// airpods_scan.swift
// Live scanner for AirPods "proximity pairing" BLE advertisements on macOS.
//
// Run:   swift airpods_scan.swift          (default RSSI floor -70 dBm)
//        swift airpods_scan.swift -55      (stricter: only very close devices)
//
// Prints one line every time a nearby AirPods advertisement CHANGES, so you can
// put buds in / take them out and watch which status bits flip.

import Foundation
import CoreBluetooth

let rssiFloor: Int = {
    if CommandLine.arguments.count > 1, let v = Int(CommandLine.arguments[1]) { return v }
    return -70
}()

// Model IDs (bytes 5-6, little-endian). Unknown ones print as hex.
let modelNames: [UInt16: String] = [
    0x2002: "AirPods (1st gen)",
    0x200F: "AirPods (2nd gen)",
    0x2013: "AirPods (3rd gen)",
    0x200E: "AirPods Pro",
    0x2014: "AirPods Pro 2",
    0x2024: "AirPods Pro 2 (USB-C)",
    0x200A: "AirPods Max",
]

func bits(_ b: UInt8) -> String {
    let s = String(b, radix: 2)
    return String(repeating: "0", count: 8 - s.count) + s
}

func hex(_ b: UInt8) -> String { String(format: "0x%02X", b) }

func battery(_ nibble: UInt8) -> String {
    nibble <= 10 ? "\(Int(nibble) * 10)%" : "--"   // 15 = unavailable (e.g. in closed case)
}

final class Scanner: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager!
    private var lastSeen: [UUID: [UInt8]] = [:]
    private let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            print("Scanning (RSSI floor \(rssiFloor) dBm). Ctrl+C to stop.")
            print("Put each bud in / take it out and note which status bits flip.\n")
            central.scanForPeripherals(
                withServices: nil,
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
            )
        case .unauthorized:
            print("Bluetooth permission denied.")
            print("System Settings > Privacy & Security > Bluetooth > enable your terminal app, then rerun.")
            exit(1)
        case .poweredOff:
            print("Bluetooth is off. Turn it on and rerun.")
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        guard rssi >= rssiFloor, rssi != 127,
              let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        else { return }

        let b = [UInt8](data)
        // [0..1] Apple company ID 0x004C (little-endian), [2] type 0x07 = proximity pairing
        guard b.count >= 11, b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07 else { return }

        let model      = UInt16(b[6]) << 8 | UInt16(b[5])
        let status     = b[7]   // in-ear / in-case / which-bud-is-primary flags
        let batt       = b[8]   // high nibble / low nibble = the two buds
        let chargeCase = b[9]   // high nibble = charging flags, low nibble = case battery
        let lid        = b[10]  // lid state / open counter

        // Only print when something changed for this device
        let key = [status, batt, chargeCase, lid]
        if lastSeen[peripheral.identifier] == key { return }
        lastSeen[peripheral.identifier] = key

        let name = modelNames[model] ?? String(format: "Unknown model 0x%04X", model)
        let budA = battery(batt >> 4), budB = battery(batt & 0x0F)
        let caseBatt = battery(chargeCase & 0x0F)
        let chargeBits = String(bits(chargeCase).prefix(4))

        // TENTATIVE: community reverse-engineering suggests bit1 and bit3 are the
        // in-ear flags for the two buds. Verify with your own in/out experiment.
        let bit1 = (status & 0x02) != 0 ? "1" : "0"
        let bit3 = (status & 0x08) != 0 ? "1" : "0"

        let t = timeFmt.string(from: Date())
        let line = [
            t,
            String(format: "%4d dBm", rssi),
            name,
            "status=\(bits(status)) (\(hex(status)))",
            "bit1=\(bit1) bit3=\(bit3)",
            "buds=\(budA)/\(budB)",
            "case=\(caseBatt)",
            "chg=\(chargeBits)",
            "lid=\(hex(lid))",
        ].joined(separator: "  ")
        print(line)
    }
}

let scanner = Scanner()
RunLoop.main.run()
