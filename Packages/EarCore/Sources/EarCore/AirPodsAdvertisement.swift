import Foundation

/// One decoded Apple "proximity pairing" Bluetooth advertisement.
///
/// AirPods constantly broadcast a short packet describing their own state.
/// Nothing has to connect or pair to read it: a Bluetooth scan just overhears
/// it. Each bud broadcasts separately, so packets alternate between the two,
/// but the counts below are the same whichever bud is talking.
///
/// Byte layout is documented in docs/BLE_PROTOCOL.md and was verified on the
/// real device.
public struct AirPodsAdvertisement: Sendable, Equatable {
    /// Bytes 5-6, little-endian. `0x2024` is AirPods Pro 2 (USB-C).
    public let model: UInt16
    /// Byte 7. In-ear flags live in bit 1 and bit 3.
    public let status: UInt8
    /// Byte 8. High nibble / low nibble are the two buds' batteries.
    public let budBatteries: UInt8
    /// Byte 9. High nibble = charging flags, low nibble = case battery.
    public let chargingAndCase: UInt8
    /// Byte 10. Lid state / open counter. Not needed for v1.
    public let lid: UInt8
    /// Signal strength in dBm, used to ignore someone else's AirPods.
    public let rssi: Int

    public init(model: UInt16, status: UInt8, budBatteries: UInt8,
                chargingAndCase: UInt8, lid: UInt8, rssi: Int) {
        self.model = model
        self.status = status
        self.budBatteries = budBatteries
        self.chargingAndCase = chargingAndCase
        self.lid = lid
        self.rssi = rssi
    }

    // MARK: - Derived signals

    /// How many buds are in an ear (0, 1 or 2).
    ///
    /// Bit 1 is "this bud", bit 3 is "the other bud". Verified with both buds
    /// in (`0x2B`, `0x0B`) and one bud in (`0x73`, `0x13`, `0x53`, `0x03`).
    public var budsInEar: Int {
        (status & 0x02 != 0 ? 1 : 0) + (status & 0x08 != 0 ? 1 : 0)
    }

    /// How many buds are sitting in the case (0, 1 or 2).
    ///
    /// The top nibble of byte 9 holds per-bud charging flags; a bud only
    /// charges in the case. `nonzeroBitCount` is a population count.
    public var budsInCase: Int {
        Int((chargingAndCase >> 4) & 0b11).nonzeroBitCount
    }

    /// Case battery in tens of percent, or `nil` when unavailable (`0xF`,
    /// which is what the broadcasting bud reports while it is out of the case).
    public var caseBatteryNibble: UInt8? {
        let n = chargingAndCase & 0x0F
        return n == 0x0F ? nil : n
    }

    /// The state to report for this one packet, before debouncing.
    public var state: EarState {
        if budsInEar > 0 { return .inEar }
        if budsInCase == 2 { return .inCase }
        // Flat-case guard: buds in a dead case do not charge, so the charging
        // flags read "out of case" even though they are inside it. A case
        // battery of 0 with nothing in an ear means a flat case, not loose buds.
        if budsInCase == 0, caseBatteryNibble == 0 { return .inCase }
        return .outOfCase
    }
}

public enum AdvertisementParser {
    /// Jash's AirPods Pro 2 (USB-C).
    public static let airPodsPro2USBC: UInt16 = 0x2024

    /// Ignore advertisements weaker than this: someone else's AirPods across
    /// the room would otherwise be mistaken for ours.
    public static let defaultRSSIFloor = -65

    /// Decode one `CBAdvertisementDataManufacturerDataKey` payload.
    ///
    /// Returns `nil` for anything that is not an Apple proximity-pairing
    /// packet, is the wrong model, or is too far away.
    public static func parse(manufacturerData: Data,
                             rssi: Int,
                             model expectedModel: UInt16 = airPodsPro2USBC,
                             rssiFloor: Int = defaultRSSIFloor) -> AirPodsAdvertisement? {
        let b = [UInt8](manufacturerData)
        // 127 is CoreBluetooth's "RSSI unavailable" marker.
        guard rssi != 127, rssi >= rssiFloor else { return nil }
        // [0..1] Apple company ID 0x004C little-endian, [2] 0x07 = proximity pairing.
        guard b.count >= 11, b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07 else { return nil }

        let model = UInt16(b[6]) << 8 | UInt16(b[5])
        guard model == expectedModel else { return nil }

        return AirPodsAdvertisement(model: model,
                                    status: b[7],
                                    budBatteries: b[8],
                                    chargingAndCase: b[9],
                                    lid: b[10],
                                    rssi: rssi)
    }
}
