import Testing
@testable import EarCore

@Test func stateRawValuesMatchTheBackendContract() {
    #expect(EarState.inEar.rawValue == "in_ear")
    #expect(EarState.outOfCase.rawValue == "out_of_case")
    #expect(EarState.inCase.rawValue == "in_case")
    #expect(EarState.unknown.rawValue == "unknown")
}

@Test func deviceAndSourceRawValuesMatchTheBackendContract() {
    #expect(DeviceKind.allCases.map(\.rawValue) == ["mac", "iphone"])
    #expect(SourceKind.allCases.map(\.rawValue) == ["ble", "motion", "connection", "manual"])
}
