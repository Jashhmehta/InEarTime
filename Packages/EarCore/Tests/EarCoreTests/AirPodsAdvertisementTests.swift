import Foundation
import Testing
@testable import EarCore

/// Build a manufacturer-data payload in the layout of docs/BLE_PROTOCOL.md.
/// `charging` is the top nibble of byte 9, `caseBattery` the low nibble
/// (0xF means unavailable).
private func advertData(status: UInt8,
                        charging: UInt8,
                        caseBattery: UInt8 = 0x05,
                        budBatteries: UInt8 = 0x77,
                        model: UInt16 = 0x2024,
                        lid: UInt8 = 0x00) -> Data {
    Data([
        0x4C, 0x00,                          // Apple company ID
        0x07,                                // proximity pairing
        0x19,                                // length
        0x01,                                // prefix
        UInt8(model & 0x00FF),               // model, little-endian
        UInt8(model >> 8),
        status,
        budBatteries,
        (charging << 4) | (caseBattery & 0x0F),
        lid,
    ])
}

private func parsed(status: UInt8, charging: UInt8, caseBattery: UInt8 = 0x05,
                    rssi: Int = -50) -> AirPodsAdvertisement? {
    AdvertisementParser.parse(
        manufacturerData: advertData(status: status, charging: charging, caseBattery: caseBattery),
        rssi: rssi)
}

// MARK: - The real samples captured on 2026-12-19

@Test("Both buds in the case, lid open", arguments: [UInt8(0x55), 0x35, 0x75, 0x15, 0x14])
func bothInCase(status: UInt8) throws {
    let a = try #require(parsed(status: status, charging: 0b1011))
    #expect(a.budsInEar == 0)
    #expect(a.budsInCase == 2)
    #expect(a.state == .inCase)
}

@Test("One bud out of the case but not in an ear",
      arguments: [UInt8(0x71), 0x11], [UInt8(0b1001), 0b1010])
func oneOutNotInEar(status: UInt8, charging: UInt8) throws {
    let a = try #require(parsed(status: status, charging: charging))
    #expect(a.budsInEar == 0)
    #expect(a.budsInCase == 1)
    #expect(a.state == .outOfCase)
}

@Test("One bud in an ear, the other in the case",
      arguments: [UInt8(0x73), 0x13, 0x53], [UInt8(0b1001), 0b1010])
func oneInEarOneInCase(status: UInt8, charging: UInt8) throws {
    let a = try #require(parsed(status: status, charging: charging))
    #expect(a.budsInEar == 1)
    #expect(a.budsInCase == 1)
    #expect(a.state == .inEar)
}

@Test("One bud in an ear, the other loose")
func oneInEarOneLoose() throws {
    let a = try #require(parsed(status: 0x03, charging: 0b1000))
    #expect(a.budsInEar == 1)
    #expect(a.budsInCase == 0)
    #expect(a.state == .inEar)
}

@Test("Both buds in the ears", arguments: [UInt8(0x2B), 0x0B])
func bothInEars(status: UInt8) throws {
    let a = try #require(parsed(status: status, charging: 0b1000))
    #expect(a.budsInEar == 2)
    #expect(a.budsInCase == 0)
    #expect(a.state == .inEar)
}

@Test("Both buds out of the case, neither in an ear")
func bothLoose() throws {
    let a = try #require(parsed(status: 0x00, charging: 0b1000))
    #expect(a.budsInEar == 0)
    #expect(a.budsInCase == 0)
    #expect(a.state == .outOfCase)
}

// MARK: - The flat-case guard

@Test("A flat case reads as in_case, not as loose buds")
func flatCaseGuard() throws {
    // Buds in a dead case do not charge, so the charging flags look like
    // "out of case" while the case battery reads 0.
    let a = try #require(parsed(status: 0x00, charging: 0b1000, caseBattery: 0x00))
    #expect(a.budsInEar == 0)
    #expect(a.budsInCase == 0)
    #expect(a.state == .inCase)
}

@Test("A zero case battery does not override buds that are in an ear")
func flatCaseDoesNotBeatInEar() throws {
    let a = try #require(parsed(status: 0x2B, charging: 0b1000, caseBattery: 0x00))
    #expect(a.state == .inEar)
}

@Test("An unavailable case battery is reported as nil, not as zero")
func caseBatteryUnavailable() throws {
    let a = try #require(parsed(status: 0x2B, charging: 0b1000, caseBattery: 0x0F))
    #expect(a.caseBatteryNibble == nil)
    // 0xF must not trip the flat-case guard.
    let loose = try #require(parsed(status: 0x00, charging: 0b1000, caseBattery: 0x0F))
    #expect(loose.state == .outOfCase)
}

// MARK: - Rejecting packets that are not ours

@Test("Non-Apple and non-proximity packets are ignored")
func rejectsForeignPackets() {
    var notApple = [UInt8](advertData(status: 0x2B, charging: 0b1000))
    notApple[0] = 0x4D
    #expect(AdvertisementParser.parse(manufacturerData: Data(notApple), rssi: -50) == nil)

    var notProximity = [UInt8](advertData(status: 0x2B, charging: 0b1000))
    notProximity[2] = 0x10
    #expect(AdvertisementParser.parse(manufacturerData: Data(notProximity), rssi: -50) == nil)
}

@Test("A different AirPods model is ignored")
func rejectsOtherModels() {
    let airPodsPro1 = advertData(status: 0x2B, charging: 0b1000, model: 0x200E)
    #expect(AdvertisementParser.parse(manufacturerData: airPodsPro1, rssi: -50) == nil)
}

@Test("Weak or unavailable signals are ignored")
func rejectsWeakSignals() {
    let data = advertData(status: 0x2B, charging: 0b1000)
    #expect(AdvertisementParser.parse(manufacturerData: data, rssi: -80) == nil)
    #expect(AdvertisementParser.parse(manufacturerData: data, rssi: 127) == nil)
    #expect(AdvertisementParser.parse(manufacturerData: data, rssi: -65) != nil)  // the floor itself passes
}

@Test("Truncated packets are ignored")
func rejectsTruncatedPackets() {
    let short = advertData(status: 0x2B, charging: 0b1000).prefix(9)
    #expect(AdvertisementParser.parse(manufacturerData: Data(short), rssi: -50) == nil)
}
