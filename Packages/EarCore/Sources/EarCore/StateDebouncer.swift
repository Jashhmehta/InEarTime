import Foundation

/// Decides when a raw observation has settled enough to be worth reporting.
///
/// Advertisements arrive several times a second and flap while a bud is being
/// moved, so a new state has to hold for `holdFor` before it is committed.
/// Time is passed in rather than read from the clock, so the rules can be
/// tested without waiting ten real seconds.
public struct StateDebouncer: Sendable {
    /// How long a new state must hold. CLAUDE.md specifies 10 s.
    public let holdFor: TimeInterval

    /// The last state that was actually reported.
    public private(set) var committed: EarState?
    /// The state currently waiting to prove itself, if any.
    public private(set) var candidate: EarState?
    private var candidateSince: Date?

    public init(holdFor: TimeInterval = 10) {
        self.holdFor = holdFor
    }

    /// Feed in one observation. Returns the state when it has just been
    /// committed, otherwise `nil`.
    @discardableResult
    public mutating func observe(_ state: EarState, at now: Date) -> EarState? {
        // Already the reported state: nothing to do, and drop any candidate
        // (a flicker that went back to where it started).
        if state == committed {
            candidate = nil
            candidateSince = nil
            return nil
        }

        if candidate != state {
            candidate = state
            candidateSince = now
            // The very first observation has nothing to compare against, so a
            // zero hold time commits it immediately.
            return holdFor <= 0 ? commit(state) : nil
        }

        guard let since = candidateSince, now.timeIntervalSince(since) >= holdFor else {
            return nil
        }
        return commit(state)
    }

    /// Re-check the waiting candidate without a new observation, for a timer
    /// tick. Needed because the final advertisement of a run may arrive before
    /// the hold time is up.
    @discardableResult
    public mutating func tick(at now: Date) -> EarState? {
        guard let candidate, let since = candidateSince,
              now.timeIntervalSince(since) >= holdFor else { return nil }
        return commit(candidate)
    }

    /// Force a state through with no waiting, for the silence watchdog: once
    /// the adverts stop there is nothing left to confirm.
    @discardableResult
    public mutating func forceCommit(_ state: EarState) -> EarState? {
        guard state != committed else { return nil }
        return commit(state)
    }

    private mutating func commit(_ state: EarState) -> EarState {
        committed = state
        candidate = nil
        candidateSince = nil
        return state
    }
}
