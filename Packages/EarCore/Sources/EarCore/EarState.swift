import Foundation

/// The vocabulary shared by the Mac app, the iPhone app and the backend RPCs.
/// The raw values are exactly the strings `report_state` accepts, so these
/// enums can be sent to Supabase without any extra mapping.

/// Which device observed the state. Mac outranks iPhone when both are live.
public enum DeviceKind: String, Codable, Sendable, CaseIterable {
    case mac
    case iphone
}

/// How the state was observed.
public enum SourceKind: String, Codable, Sendable, CaseIterable {
    case ble         // Mac: Apple proximity-pairing advertisements
    case motion      // iPhone: CMHeadphoneMotionManager
    case connection  // iPhone: audio route changes
    case manual      // typed in by hand
}

/// What the AirPods are doing. `unknown` never wins a merge on the server.
public enum EarState: String, Codable, Sendable, CaseIterable {
    case inEar      = "in_ear"
    case outOfCase  = "out_of_case"
    case inCase     = "in_case"
    case unknown

    /// True while at least one bud is in an ear.
    public var isInEar: Bool { self == .inEar }
}

public enum EarCore {
    /// Bumped by hand so the apps can show which core they were built against.
    public static let version = "0.1.0"
}
