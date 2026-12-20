import EarCore
import Foundation
import Observation
import OSLog
import Supabase
import WidgetKit

/// The iPhone app's brain. Mirrors the Mac's `TrackerEngine`: debounced state
/// changes with a fresh event id, a 60 s heartbeat, an offline queue, and
/// today's totals for the UI. What differs is where the state comes from —
/// headphone motion and the audio route rather than Bluetooth advertisements.
@MainActor
@Observable
final class PhoneTrackerEngine {
    // MARK: - What the UI reads

    private(set) var summary: TodaySummary?
    private(set) var reportedState: EarState = .unknown
    private(set) var queuedCount = 0
    private(set) var lastError: String?
    private(set) var lastSentAt: Date?
    private(set) var isSignedIn = false
    private(set) var signedInEmail: String?
    private(set) var now: Date = .now

    let monitor = EarMonitor()

    var rawState: EarState { monitor.state }

    // MARK: - Internals

    private let service: EarService
    private let queue: OfflineQueue
    private var debouncer = StateDebouncer(holdFor: 10)

    private var summaryReceivedAt: Date?
    private var lastHeartbeatAt: Date?
    private var ticker: Task<Void, Never>?
    private var authWatcher: Task<Void, Never>?
    private var realtimeWatcher: Task<Void, Never>?

    private let heartbeatInterval: TimeInterval = 60

    init(service: EarService) {
        self.service = service
        self.queue = OfflineQueue(fileURL: OfflineQueue.defaultFileURL(device: .iphone))
        self.isSignedIn = service.isSignedIn
        self.signedInEmail = service.signedInEmail
        EarLog.auth.info("phone engine init, session restored from keychain: \(service.isSignedIn, privacy: .public)")
    }

    // MARK: - Lifecycle

    func start() {
        monitor.onChange = { [weak self] state in
            self?.observe(state)
        }
        monitor.start()
        startTicker()
        watchAuth()
        watchPresence()
        Task { await refreshQueueCount() }
        if isSignedIn { Task { await loadSummary() } }
    }

    /// One timer drives everything periodic: the motion gap, the debounce hold
    /// expiring, the heartbeat and the live-ticking total.
    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                await self.tick()
            }
        }
    }

    private func tick() async {
        now = .now
        monitor.tick(now: now)

        // The last change can land before the 10 s hold is up, so the candidate
        // needs re-checking even when nothing new is arriving.
        if let settled = debouncer.tick(at: now) {
            report(state: settled, at: now)
        }

        if let last = lastHeartbeatAt, now.timeIntervalSince(last) >= heartbeatInterval {
            await sendHeartbeat()
        } else if lastHeartbeatAt == nil, isSignedIn {
            await sendHeartbeat()
        }
    }

    private func observe(_ state: EarState) {
        if let settled = debouncer.observe(state, at: .now) {
            report(state: settled, at: .now)
        }
    }

    private func watchAuth() {
        authWatcher?.cancel()
        authWatcher = Task { [weak self] in
            guard let self else { return }
            for await (event, session) in await service.authStateChanges {
                EarLog.auth.info("auth event \(String(describing: event), privacy: .public), session: \(session != nil, privacy: .public)")
                self.isSignedIn = session != nil
                self.signedInEmail = self.service.signedInEmail
                if session != nil { await self.loadSummary() }
            }
        }
    }

    /// CLAUDE.md: subscribe to Realtime on `device_presence` and reload the
    /// widget whenever anything changes, so the Home Screen follows the Mac
    /// without waiting for its own 15-minute timeline.
    private func watchPresence() {
        realtimeWatcher?.cancel()
        realtimeWatcher = Task { [weak self] in
            guard let self else { return }
            let channel = self.service.client.channel("ineartime-presence")
            let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "device_presence")
            await channel.subscribe()
            EarLog.network.info("subscribed to device_presence")
            for await _ in changes {
                WidgetCenter.shared.reloadAllTimelines()
                await self.loadSummary()
            }
        }
    }

    // MARK: - Signing in

    func signIn(email: String, password: String) async {
        lastError = nil
        do {
            try await service.signIn(email: email, password: password)
            isSignedIn = true
            signedInEmail = service.signedInEmail
            await loadSummary()
        } catch {
            lastError = Self.readable(error)
        }
    }

    func signOut() async {
        try? await service.signOut()
        isSignedIn = false
        signedInEmail = nil
        summary = nil
    }

    // MARK: - Talking to the server

    /// Every debounced change gets a fresh event id, which is what makes a
    /// retry safe: the server ignores an id it has already stored.
    private func report(state: EarState, at: Date) {
        reportedState = state
        EarLog.tracker.info("phone committed \(state.rawValue, privacy: .public)")
        // The phone cannot count buds, so those stay nil rather than guessing.
        let pending = PendingReport(device: .iphone,
                                    source: .motion,
                                    state: state,
                                    budsInEar: nil,
                                    budsInCase: nil,
                                    observedAt: at,
                                    meta: ["motion": String(monitor.motionIsStreaming),
                                           "route": String(monitor.airPodsRoutePresent)])
        Task { await sendOrQueue(pending) }
    }

    private func sendOrQueue(_ pending: PendingReport) async {
        guard isSignedIn else {
            EarLog.network.notice("not signed in, queueing \(pending.state.rawValue, privacy: .public)")
            await queue.enqueue(pending)
            await refreshQueueCount()
            return
        }
        do {
            let fresh = try await service.send(pending)
            EarLog.network.info("sent \(pending.state.rawValue, privacy: .public), today now \(fresh.inEarSeconds)s in ear")
            apply(fresh)
            await flushQueue()
        } catch {
            EarLog.network.error("send failed: \(error.localizedDescription, privacy: .public)")
            lastError = Self.readable(error)
            await queue.enqueue(pending)
            await refreshQueueCount()
        }
    }

    /// "This phone is still watching, and this is what it sees." No event id,
    /// so it never creates history, and never queued: a heartbeat replayed
    /// later is a lie about the past.
    private func sendHeartbeat() async {
        guard isSignedIn else { return }
        lastHeartbeatAt = .now
        do {
            let fresh = try await service.reportState(
                device: .iphone,
                source: .motion,
                state: debouncer.committed ?? .unknown,
                budsInEar: nil,
                budsInCase: nil,
                observedAt: .now,
                eventID: nil,
                meta: ["motion": String(monitor.motionIsStreaming),
                       "route": String(monitor.airPodsRoutePresent)])
            apply(fresh)
            await flushQueue()
        } catch {
            EarLog.network.error("heartbeat failed: \(error.localizedDescription, privacy: .public)")
            lastError = Self.readable(error)
        }
    }

    private func loadSummary() async {
        do {
            apply(try await service.todaySummary())
        } catch {
            lastError = Self.readable(error)
        }
    }

    private func flushQueue() async {
        let sent = await queue.flush { [service] report in
            _ = try await service.send(report)
        }
        if sent > 0 { await refreshQueueCount() }
    }

    private func refreshQueueCount() async {
        queuedCount = await queue.count
    }

    private func apply(_ fresh: TodaySummary) {
        summary = fresh
        summaryReceivedAt = .now
        lastSentAt = .now
        lastError = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - What the UI shows

    /// Today's in-ear total, carried forward locally between server refreshes
    /// so the number ticks instead of jumping once a minute.
    var displayedInEarSeconds: Int {
        guard let summary else { return 0 }
        guard summary.isInEar, summary.trackerLive, let since = summaryReceivedAt else {
            return summary.inEarSeconds
        }
        return summary.inEarSeconds + Int(now.timeIntervalSince(since))
    }

    var displayedOutOfCaseSeconds: Int {
        guard let summary else { return 0 }
        guard summary.isOutOfCase, summary.trackerLive, let since = summaryReceivedAt else {
            return summary.outOfCaseSeconds
        }
        return summary.outOfCaseSeconds + Int(now.timeIntervalSince(since))
    }

    var isInEarNow: Bool { summary?.isInEar == true && summary?.trackerLive == true }

    private static func readable(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "Offline (\(urlError.code.rawValue)). Changes are being queued."
        }
        return error.localizedDescription
    }
}
