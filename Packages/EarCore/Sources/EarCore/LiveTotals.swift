import Foundation

public extension TodaySummary {
    /// Today's in-ear total, carried forward locally to `now`.
    ///
    /// Between server refreshes the apps tick the number themselves so it
    /// counts smoothly instead of jumping once a minute. `receivedAt` is when
    /// this summary arrived.
    func displayedInEarSeconds(at now: Date, receivedAt: Date?) -> Int {
        carriedForward(base: inEarSeconds, isRunning: isInEar, at: now, receivedAt: receivedAt)
    }

    /// Today's out-of-case total, carried forward the same way.
    func displayedOutOfCaseSeconds(at now: Date, receivedAt: Date?) -> Int {
        carriedForward(base: outOfCaseSeconds, isRunning: isOutOfCase, at: now, receivedAt: receivedAt)
    }

    /// The instant today's totals go back to zero: midnight in the tracking
    /// time zone. The server decides this, not the device, so the apps read it
    /// off `dayStart` rather than working it out from the local calendar.
    ///
    /// Adding 24 hours is safe here because the tracking zone is IST, which has
    /// no daylight saving. A zone that did would need real calendar arithmetic.
    var nextDayStart: Date { dayStart.addingTimeInterval(24 * 60 * 60) }

    private func carriedForward(base: Int, isRunning: Bool, at now: Date, receivedAt: Date?) -> Int {
        guard isRunning, trackerLive, let receivedAt else { return base }

        // If the clock crossed midnight while we were holding this summary,
        // yesterday's total no longer belongs to today. The session is still
        // running, so today's total is simply the time since midnight. Without
        // this the menu bar would keep climbing past midnight until the next
        // heartbeat landed and the server corrected it.
        if now >= nextDayStart {
            return max(0, Int(now.timeIntervalSince(nextDayStart)))
        }
        return base + max(0, Int(now.timeIntervalSince(receivedAt)))
    }
}
