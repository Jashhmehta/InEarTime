import Foundation

/// Reports `unknown` when the AirPods stop broadcasting.
///
/// Closing the case lid stops the broadcasts entirely, and so does walking out
/// of range. Either way we can no longer tell what the buds are doing, so after
/// `silenceAfter` with no matching advertisement the state becomes `unknown`.
/// The `in_case` that preceded a lid close was already reported, so the server
/// still closes that session at the right moment.
public struct SilenceWatchdog: Sendable {
    /// CLAUDE.md specifies 60 s.
    public let silenceAfter: TimeInterval
    public private(set) var lastAdvertisement: Date?

    public init(silenceAfter: TimeInterval = 60) {
        self.silenceAfter = silenceAfter
    }

    public mutating func sawAdvertisement(at now: Date) {
        lastAdvertisement = now
    }

    /// True once nothing has been heard for longer than `silenceAfter`.
    /// Before the first advertisement there is nothing to be silent about.
    public func isSilent(at now: Date) -> Bool {
        guard let lastAdvertisement else { return false }
        return now.timeIntervalSince(lastAdvertisement) >= silenceAfter
    }
}
