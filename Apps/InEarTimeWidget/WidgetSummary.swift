import Foundation

/// The widget deliberately does not link EarCore or the Supabase SDK.
///
/// A widget extension runs under a hard memory limit and is killed if it goes
/// over, so it carries its own small model and a single `URLSession` call
/// instead of the whole client library. It also has no login: a free Apple ID
/// gives no dependable shared keychain or App Group, so it authenticates with
/// the build-time token from Secrets.xcconfig and the `widget_summary` RPC,
/// which is read-only and takes that token as an argument.
struct WidgetSummary: Equatable {
    var inEarSeconds: Int
    var outOfCaseSeconds: Int
    var estimatedInEarSeconds: Int
    var isInEar: Bool
    var isOutOfCase: Bool
    var trackerLive: Bool
    var lastHeartbeat: Date?

    static let placeholder = WidgetSummary(
        inEarSeconds: 3 * 3600 + 42 * 60, outOfCaseSeconds: 5 * 3600,
        estimatedInEarSeconds: 0, isInEar: true, isOutOfCase: true,
        trackerLive: true, lastHeartbeat: .now)

    static let empty = WidgetSummary(
        inEarSeconds: 0, outOfCaseSeconds: 0, estimatedInEarSeconds: 0,
        isInEar: false, isOutOfCase: false, trackerLive: false, lastHeartbeat: nil)

    /// Where a self-ticking `Text(timerInterval:)` should start so that it
    /// reads as today's running total. No timeline refresh is needed to make
    /// it count: iOS ticks it on its own.
    var tickingStart: Date { Date().addingTimeInterval(-Double(inEarSeconds)) }
}

extension WidgetSummary: Decodable {
    private enum CodingKeys: String, CodingKey {
        case inEarSeconds = "in_ear_seconds"
        case outOfCaseSeconds = "out_of_case_seconds"
        case estimatedInEarSeconds = "estimated_in_ear_seconds"
        case isInEar = "is_in_ear"
        case isOutOfCase = "is_out_of_case"
        case trackerLive = "tracker_live"
        case lastHeartbeat = "last_heartbeat"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inEarSeconds = try c.decodeIfPresent(Int.self, forKey: .inEarSeconds) ?? 0
        outOfCaseSeconds = try c.decodeIfPresent(Int.self, forKey: .outOfCaseSeconds) ?? 0
        estimatedInEarSeconds = try c.decodeIfPresent(Int.self, forKey: .estimatedInEarSeconds) ?? 0
        isInEar = try c.decodeIfPresent(Bool.self, forKey: .isInEar) ?? false
        isOutOfCase = try c.decodeIfPresent(Bool.self, forKey: .isOutOfCase) ?? false
        trackerLive = try c.decodeIfPresent(Bool.self, forKey: .trackerLive) ?? false
        lastHeartbeat = Self.date(try c.decodeIfPresent(String.self, forKey: .lastHeartbeat))
    }

    /// Postgres returns timestamps with or without fractional seconds and with
    /// a numeric offset such as +05:30, so both shapes are tried.
    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        for options in [[ISO8601DateFormatter.Options.withInternetDateTime, .withFractionalSeconds],
                        [.withInternetDateTime]] {
            let f = ISO8601DateFormatter()
            f.formatOptions = ISO8601DateFormatter.Options(options)
            if let d = f.date(from: text) { return d }
        }
        return nil
    }
}

enum WidgetSummaryClient {
    enum Failure: LocalizedError {
        case notConfigured(String)
        case server(Int)

        var errorDescription: String? {
            switch self {
            case .notConfigured(let key): "Missing \(key)"
            case .server(let code): "Server error \(code)"
            }
        }
    }

    static func fetch() async throws -> WidgetSummary {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let urlText = info["SUPABASE_URL"] as? String,
              let base = URL(string: urlText) else {
            throw Failure.notConfigured("SUPABASE_URL")
        }
        guard let key = info["SUPABASE_PUBLISHABLE_KEY"] as? String, !key.isEmpty else {
            throw Failure.notConfigured("SUPABASE_PUBLISHABLE_KEY")
        }
        guard let token = info["WIDGET_TOKEN"] as? String, !token.isEmpty else {
            throw Failure.notConfigured("WIDGET_TOKEN")
        }

        var request = URLRequest(url: base.appending(path: "rest/v1/rpc/widget_summary"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["p_token": token])
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.server(http.statusCode)
        }
        return try JSONDecoder().decode(WidgetSummary.self, from: data)
    }
}

extension Int {
    /// "5h 42m", or "42m" under an hour.
    var asHoursAndMinutes: String {
        let total = Swift.max(0, self)
        let hours = total / 3600, minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
