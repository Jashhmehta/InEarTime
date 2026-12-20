import Foundation
import Testing
@testable import EarCore

/// Wearing them since 08:40, 5h 42m banked by the time the summary arrived.
private let runningJSON = """
{
  "day_start": "2026-12-20T00:00:00+05:30",
  "server_now": "2026-12-20T23:50:00+05:30",
  "in_ear_seconds": 20520,
  "out_of_case_seconds": 23400,
  "estimated_in_ear_seconds": 0,
  "is_in_ear": true,
  "is_out_of_case": true,
  "current_in_ear_started_at": "2026-12-20T08:40:00+05:30",
  "tracker_live": true,
  "last_heartbeat": "2026-12-20T23:49:30+05:30",
  "devices": []
}
"""

private func summary(_ json: String = runningJSON) throws -> TodaySummary {
    try JSONDecoder().decode(TodaySummary.self, from: Data(json.utf8))
}

private func ist(_ text: String) -> Date {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: text)!
}

@Test("Between refreshes the total carries forward from where the server left it")
func carriesForwardWhileRunning() throws {
    let s = try summary()
    let received = ist("2026-12-20T23:50:00+05:30")
    let now = ist("2026-12-20T23:50:45+05:30")
    #expect(s.displayedInEarSeconds(at: now, receivedAt: received) == 20520 + 45)
    #expect(s.displayedOutOfCaseSeconds(at: now, receivedAt: received) == 23400 + 45)
}

@Test("Once midnight passes the total restarts from zero rather than climbing")
func resetsAtMidnight() throws {
    let s = try summary()
    let received = ist("2026-12-20T23:50:00+05:30")

    // Ten minutes later it is 00:00 and a new day has begun.
    #expect(s.displayedInEarSeconds(at: ist("2026-12-21T00:00:00+05:30"),
                                    receivedAt: received) == 0)

    // Still wearing them twenty minutes into the new day: that is all that counts.
    #expect(s.displayedInEarSeconds(at: ist("2026-12-21T00:20:00+05:30"),
                                    receivedAt: received) == 1200)
    #expect(s.displayedOutOfCaseSeconds(at: ist("2026-12-21T00:20:00+05:30"),
                                        receivedAt: received) == 1200)
}

@Test("A stopped tracker shows the server's figure untouched")
func doesNotTickWhenNotRunning() throws {
    let paused = runningJSON
        .replacingOccurrences(of: "\"tracker_live\": true", with: "\"tracker_live\": false")
    let s = try summary(paused)
    let now = ist("2026-12-21T04:00:00+05:30")
    #expect(s.displayedInEarSeconds(at: now, receivedAt: ist("2026-12-20T23:50:00+05:30")) == 20520)
}

@Test("A clock that jumps backwards never subtracts time")
func clockGoingBackwardsIsHarmless() throws {
    let s = try summary()
    let received = ist("2026-12-20T23:50:00+05:30")
    let now = ist("2026-12-20T23:49:00+05:30")
    #expect(s.displayedInEarSeconds(at: now, receivedAt: received) == 20520)
}

@Test("The next reset is midnight in the tracking time zone")
func nextDayStartIsMidnight() throws {
    #expect(try summary().nextDayStart == ist("2026-12-21T00:00:00+05:30"))
}
