import Foundation

/// Postgres hands back timestamps in a few shapes ("+05:30" or "Z", with or
/// without fractional seconds), so parse leniently rather than trusting one
/// exact format.
enum PostgresDate {
    /// ISO8601DateFormatter is not Sendable, so rather than share one and lie
    /// to the compiler about it, build one per call. These run a handful of
    /// times a minute, so the cost does not matter.
    private static func formatter(fractionalSeconds: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractionalSeconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return f
    }

    static func parse(_ string: String) -> Date? {
        formatter(fractionalSeconds: true).date(from: string)
            ?? formatter(fractionalSeconds: false).date(from: string)
    }

    static func string(from date: Date) -> String {
        formatter(fractionalSeconds: true).string(from: date)
    }
}

/// One device's last known claim, as `device_presence` records it.
public struct DevicePresence: Sendable, Equatable, Decodable {
    public let device: String
    public let state: EarState
    public let budsInEar: Int?
    public let budsInCase: Int?
    public let since: Date?
    public let lastHeartbeat: Date?

    /// A device's claim only counts while its heartbeat is under 3 minutes old.
    public func isLive(now: Date = .now) -> Bool {
        guard let lastHeartbeat else { return false }
        return now.timeIntervalSince(lastHeartbeat) < 180
    }

    private enum CodingKeys: String, CodingKey {
        case device, state, since
        case budsInEar = "buds_in_ear"
        case budsInCase = "buds_in_case"
        case lastHeartbeat = "last_heartbeat"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        device = try c.decode(String.self, forKey: .device)
        // An unrecognised state must not crash the app.
        state = EarState(rawValue: try c.decode(String.self, forKey: .state)) ?? .unknown
        budsInEar = try c.decodeIfPresent(Int.self, forKey: .budsInEar)
        budsInCase = try c.decodeIfPresent(Int.self, forKey: .budsInCase)
        since = try c.decodeIfPresent(String.self, forKey: .since).flatMap(PostgresDate.parse)
        lastHeartbeat = try c.decodeIfPresent(String.self, forKey: .lastHeartbeat).flatMap(PostgresDate.parse)
    }
}

/// The JSON that `report_state`, `today_summary` and `widget_summary` all return.
public struct TodaySummary: Sendable, Equatable, Decodable {
    public let inEarSeconds: Int
    public let outOfCaseSeconds: Int
    /// Part of `inEarSeconds` that the server had to estimate.
    public let estimatedInEarSeconds: Int
    public let isInEar: Bool
    public let isOutOfCase: Bool
    public let currentInEarStartedAt: Date?
    /// True while some device's heartbeat is under 3 minutes old.
    public let trackerLive: Bool
    public let lastHeartbeat: Date?
    public let serverNow: Date
    public let dayStart: Date
    public let devices: [DevicePresence]

    private enum CodingKeys: String, CodingKey {
        case devices
        case inEarSeconds = "in_ear_seconds"
        case outOfCaseSeconds = "out_of_case_seconds"
        case estimatedInEarSeconds = "estimated_in_ear_seconds"
        case isInEar = "is_in_ear"
        case isOutOfCase = "is_out_of_case"
        case currentInEarStartedAt = "current_in_ear_started_at"
        case trackerLive = "tracker_live"
        case lastHeartbeat = "last_heartbeat"
        case serverNow = "server_now"
        case dayStart = "day_start"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inEarSeconds = try c.decode(Int.self, forKey: .inEarSeconds)
        outOfCaseSeconds = try c.decode(Int.self, forKey: .outOfCaseSeconds)
        estimatedInEarSeconds = try c.decode(Int.self, forKey: .estimatedInEarSeconds)
        isInEar = try c.decode(Bool.self, forKey: .isInEar)
        isOutOfCase = try c.decode(Bool.self, forKey: .isOutOfCase)
        trackerLive = try c.decode(Bool.self, forKey: .trackerLive)
        devices = try c.decodeIfPresent([DevicePresence].self, forKey: .devices) ?? []

        func date(_ key: CodingKeys) throws -> Date? {
            try c.decodeIfPresent(String.self, forKey: key).flatMap(PostgresDate.parse)
        }
        currentInEarStartedAt = try date(.currentInEarStartedAt)
        lastHeartbeat = try date(.lastHeartbeat)
        guard let now = try date(.serverNow), let start = try date(.dayStart) else {
            throw DecodingError.dataCorruptedError(
                forKey: .serverNow, in: c,
                debugDescription: "server_now or day_start was not a readable timestamp")
        }
        serverNow = now
        dayStart = start
    }

    /// Where the widget's ticking timer should start counting from, so that
    /// `Text(start, style: .timer)` reads as today's total.
    /// Only meaningful while `isInEar && trackerLive`.
    public func tickingTimerStart(now: Date = .now) -> Date {
        now.addingTimeInterval(-Double(inEarSeconds))
    }
}

/// One row of `daily_totals`, for the history charts in v1.1.
public struct DailyTotal: Sendable, Equatable, Decodable {
    public let day: String
    public let inEarSeconds: Int
    public let outOfCaseSeconds: Int

    private enum CodingKeys: String, CodingKey {
        case day
        case inEarSeconds = "in_ear_seconds"
        case outOfCaseSeconds = "out_of_case_seconds"
    }
}
