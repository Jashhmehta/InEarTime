import Foundation
import Supabase

/// Talks to Supabase. The apps only ever call the four RPCs in CLAUDE.md;
/// the tables themselves are read-only to clients because of row level security.
public final class EarService: Sendable {
    public let client: SupabaseClient

    public init(supabaseURL: URL, publishableKey: String) {
        self.client = SupabaseClient(supabaseURL: supabaseURL, supabaseKey: publishableKey)
    }

    /// Reads the Supabase URL and publishable key that the build baked into
    /// Info.plist from Config/Secrets.xcconfig.
    public convenience init(bundle: Bundle = .main) throws {
        guard let urlString = bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
              let url = URL(string: urlString), url.scheme != nil else {
            throw EarServiceError.missingConfiguration("SUPABASE_URL")
        }
        guard let key = bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String,
              !key.isEmpty else {
            throw EarServiceError.missingConfiguration("SUPABASE_PUBLISHABLE_KEY")
        }
        self.init(supabaseURL: url, publishableKey: key)
    }

    // MARK: - Auth
    //
    // Sign-ups are disabled on the project, so there is exactly one user.
    // supabase-swift stores the session in the keychain and refreshes it, so
    // the password is typed once per device and never stored by us.

    /// The signed-in session, if any. Safe to read from any thread.
    public var currentSession: Session? { client.auth.currentSession }
    public var isSignedIn: Bool { currentSession != nil }
    public var signedInEmail: String? { client.auth.currentUser?.email }

    @discardableResult
    public func signIn(email: String, password: String) async throws -> Session {
        try await client.auth.signIn(email: email, password: password)
    }

    public func signOut() async throws {
        try await client.auth.signOut()
    }

    /// Emits every time the session appears, refreshes or goes away, so the UI
    /// can swap between the sign-in screen and the main view.
    public var authStateChanges: AsyncStream<(event: AuthChangeEvent, session: Session?)> {
        get async { await client.auth.authStateChanges }
    }

    // MARK: - RPCs

    /// Report a state. Pass `eventID` for a debounced state change (a fresh
    /// UUID each time, which makes retries idempotent) and `nil` for the 60 s
    /// heartbeat. Returns today's summary as the server now sees it.
    @discardableResult
    public func reportState(device: DeviceKind,
                            source: SourceKind,
                            state: EarState,
                            budsInEar: Int? = nil,
                            budsInCase: Int? = nil,
                            observedAt: Date = .now,
                            eventID: UUID?,
                            meta: [String: String] = [:]) async throws -> TodaySummary {
        let params = ReportStateParams(device: device.rawValue,
                                       source: source.rawValue,
                                       state: state.rawValue,
                                       budsInEar: budsInEar,
                                       budsInCase: budsInCase,
                                       observedAt: PostgresDate.string(from: observedAt),
                                       eventID: eventID?.uuidString.lowercased(),
                                       meta: meta)
        return try await client.rpc("report_state", params: params)
            .execute()
            .value
    }

    /// Resend a queued state change. Reuses the queued `id` as the event id, so
    /// a replay that already landed is ignored by the server.
    @discardableResult
    public func send(_ report: PendingReport) async throws -> TodaySummary {
        try await reportState(device: report.device,
                              source: report.source,
                              state: report.state,
                              budsInEar: report.budsInEar,
                              budsInCase: report.budsInCase,
                              observedAt: report.observedAt,
                              eventID: report.id,
                              meta: report.meta)
    }

    public func todaySummary(timeZone: String = EarService.defaultTimeZone) async throws -> TodaySummary {
        try await client.rpc("today_summary", params: TimeZoneParams(tz: timeZone))
            .execute()
            .value
    }

    public func dailyTotals(days: Int = 30,
                            timeZone: String = EarService.defaultTimeZone) async throws -> [DailyTotal] {
        try await client.rpc("daily_totals", params: DailyTotalsParams(days: days, tz: timeZone))
            .execute()
            .value
    }

    /// The backend defaults to IST; this keeps the apps explicit about it.
    public static let defaultTimeZone = "Asia/Kolkata"
}

public enum EarServiceError: LocalizedError, Equatable {
    case missingConfiguration(String)

    public var errorDescription: String? {
        switch self {
        case .missingConfiguration(let key):
            "\(key) is missing from Info.plist. Fill it in in Config/Secrets.xcconfig and run xcodegen generate."
        }
    }
}

// MARK: - RPC parameter shapes
//
// The keys are exactly the function argument names Postgres expects.

private struct ReportStateParams: Encodable {
    let device: String
    let source: String
    let state: String
    let budsInEar: Int?
    let budsInCase: Int?
    let observedAt: String
    let eventID: String?
    let meta: [String: String]

    enum CodingKeys: String, CodingKey {
        case device = "p_device"
        case source = "p_source"
        case state = "p_state"
        case budsInEar = "p_buds_in_ear"
        case budsInCase = "p_buds_in_case"
        case observedAt = "p_observed_at"
        case eventID = "p_event_id"
        case meta = "p_meta"
    }
}

private struct TimeZoneParams: Encodable {
    let tz: String
    enum CodingKeys: String, CodingKey { case tz = "p_tz" }
}

private struct DailyTotalsParams: Encodable {
    let days: Int
    let tz: String
    enum CodingKeys: String, CodingKey {
        case days = "p_days"
        case tz = "p_tz"
    }
}
