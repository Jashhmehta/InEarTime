import Foundation
import Testing
@testable import EarCore

/// A realistic payload from `today_summary`, with the IST offset and the
/// fractional seconds Postgres actually sends.
private let sampleJSON = """
{
  "day_start": "2026-12-20T00:00:00+05:30",
  "server_now": "2026-12-20T09:15:30.123456+05:30",
  "in_ear_seconds": 20520,
  "out_of_case_seconds": 23400,
  "estimated_in_ear_seconds": 600,
  "is_in_ear": true,
  "is_out_of_case": true,
  "current_in_ear_started_at": "2026-12-20T08:40:00+05:30",
  "tracker_live": true,
  "last_heartbeat": "2026-12-20T09:15:12+05:30",
  "devices": [
    {"device": "mac", "state": "in_ear", "buds_in_ear": 2, "buds_in_case": 0,
     "since": "2026-12-20T08:40:00+05:30", "last_heartbeat": "2026-12-20T09:15:12+05:30"},
    {"device": "iphone", "state": "unknown", "buds_in_ear": null, "buds_in_case": null,
     "since": null, "last_heartbeat": null}
  ]
}
"""

@Test("A full summary payload decodes, offsets and fractional seconds included")
func decodesFullSummary() throws {
    let s = try JSONDecoder().decode(TodaySummary.self, from: Data(sampleJSON.utf8))
    #expect(s.inEarSeconds == 20520)
    #expect(s.outOfCaseSeconds == 23400)
    #expect(s.estimatedInEarSeconds == 600)
    #expect(s.isInEar)
    #expect(s.isOutOfCase)
    #expect(s.trackerLive)
    #expect(s.devices.count == 2)
    #expect(s.devices[0].state == .inEar)
    #expect(s.devices[0].budsInEar == 2)
    #expect(s.devices[1].state == .unknown)
    #expect(s.devices[1].budsInEar == nil)
    #expect(s.devices[1].lastHeartbeat == nil)

    // 2026-12-20T00:00:00+05:30 is 2026-12-19T18:30:00Z
    #expect(s.dayStart == Date(timeIntervalSince1970: 1_797_705_000))
    #expect(s.currentInEarStartedAt != nil)
}

@Test("An empty day decodes without devices")
func decodesEmptyDay() throws {
    let json = """
    {"day_start": "2026-12-20T00:00:00+05:30", "server_now": "2026-12-20T00:00:05Z",
     "in_ear_seconds": 0, "out_of_case_seconds": 0, "estimated_in_ear_seconds": 0,
     "is_in_ear": false, "is_out_of_case": false, "current_in_ear_started_at": null,
     "tracker_live": false, "last_heartbeat": null, "devices": []}
    """
    let s = try JSONDecoder().decode(TodaySummary.self, from: Data(json.utf8))
    #expect(s.inEarSeconds == 0)
    #expect(s.trackerLive == false)
    #expect(s.currentInEarStartedAt == nil)
    #expect(s.devices.isEmpty)
}

@Test("An unfamiliar state string decodes as unknown rather than throwing")
func unknownStateIsTolerated() throws {
    let json = """
    {"device": "mac", "state": "teleported", "buds_in_ear": 0, "buds_in_case": 0,
     "since": null, "last_heartbeat": null}
    """
    let d = try JSONDecoder().decode(DevicePresence.self, from: Data(json.utf8))
    #expect(d.state == .unknown)
}

@Test("A device counts as live only while its heartbeat is under three minutes old")
func presenceLiveness() throws {
    let now = Date(timeIntervalSince1970: 1_766_200_000)
    func presence(heartbeatSecondsAgo: Int?) throws -> DevicePresence {
        let hb = heartbeatSecondsAgo.map {
            "\"\(PostgresDate.string(from: now.addingTimeInterval(-Double($0))))\""
        } ?? "null"
        let json = """
        {"device": "mac", "state": "in_ear", "buds_in_ear": 2, "buds_in_case": 0,
         "since": null, "last_heartbeat": \(hb)}
        """
        return try JSONDecoder().decode(DevicePresence.self, from: Data(json.utf8))
    }
    #expect(try presence(heartbeatSecondsAgo: 10).isLive(now: now))
    #expect(try presence(heartbeatSecondsAgo: 179).isLive(now: now))
    #expect(try presence(heartbeatSecondsAgo: 181).isLive(now: now) == false)
    #expect(try presence(heartbeatSecondsAgo: nil).isLive(now: now) == false)
}

@Test("The widget's ticking timer starts today's total before now")
func tickingTimerStart() throws {
    let s = try JSONDecoder().decode(TodaySummary.self, from: Data(sampleJSON.utf8))
    let now = Date(timeIntervalSince1970: 1_766_200_000)
    #expect(s.tickingTimerStart(now: now) == now.addingTimeInterval(-20520))
}

@Test("Durations format for the menu bar and the detail panel")
func durationFormatting() {
    #expect(20520.asHoursAndMinutes == "5h 42m")
    #expect(2520.asHoursAndMinutes == "42m")
    #expect(0.asHoursAndMinutes == "0m")
    #expect((-5).asHoursAndMinutes == "0m")
    #expect(20527.asClock == "5:42:07")
    #expect(59.asClock == "0:00:59")
}

@Test("The live server's own empty-day payload decodes")
func decodesRealServerPayload() throws {
    // Captured from widget_summary on the live project before any device had
    // reported, 2026-12-20 IST. Note day_start has no fractional seconds while
    // server_now does, and there is no devices key shape surprise.
    let json = """
    {"devices": [], "day_start": "2026-12-19T18:30:00+00:00",
     "is_in_ear": false, "server_now": "2026-12-19T19:32:57.29813+00:00",
     "tracker_live": false, "in_ear_seconds": 0, "is_out_of_case": false,
     "last_heartbeat": null, "out_of_case_seconds": 0,
     "estimated_in_ear_seconds": 0, "current_in_ear_started_at": null}
    """
    let s = try JSONDecoder().decode(TodaySummary.self, from: Data(json.utf8))
    #expect(s.inEarSeconds == 0)
    #expect(s.trackerLive == false)
    #expect(s.devices.isEmpty)
    // Midnight IST is 18:30 UTC the day before.
    #expect(s.dayStart == Date(timeIntervalSince1970: 1_797_705_000))
}
