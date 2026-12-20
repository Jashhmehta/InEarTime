import EarCore
import Foundation
import Observation
import OSLog

/// The Mac app's brain: turns Bluetooth advertisements into debounced state
/// changes, sends them to Supabase, keeps the 60 s heartbeat going, and holds
/// what the menu bar shows.
@MainActor
@Observable
final class TrackerEngine {
    // MARK: - What the UI reads

    private(set) var summary: TodaySummary?
    private(set) var lastAdvertisement: AirPodsAdvertisement?
    /// The state of the most recent advertisement, before debouncing.
    private(set) var rawState: EarState = .unknown
    /// The state last actually sent to the server.
    private(set) var reportedState: EarState = .unknown
    private(set) var queuedCount = 0
    private(set) var lastError: String?
    private(set) var lastSentAt: Date?
    private(set) var isSignedIn = false
    private(set) var signedInEmail: String?
    /// Bumped once a second so the live totals below re-render.
    private(set) var now: Date = .now

    var scannerStatus: BluetoothScanner.Status { scanner.status }

    let scanner = BluetoothScanner()

    // MARK: - Internals

    private let service: EarService
    private let queue: OfflineQueue
    private var debouncer = StateDebouncer(holdFor: 10)
    private var watchdog = SilenceWatchdog(silenceAfter: 60)

    /// When the current `summary` was received here, so totals can tick on
    /// without trusting the Mac's clock to match the server's.
    private var summaryReceivedAt: Date?
    private var lastHeartbeatAt: Date?
    private var ticker: Task<Void, Never>?
    private var authWatcher: Task<Void, Never>?

    /// CLAUDE.md: heartbeat every 60 s while running.
    private let heartbeatInterval: TimeInterval = 60

    /// Logs the raw bud counts once a second, which is what makes the Mac
    /// usable as ground truth against the iPhone's motion log. The server only
    /// ever sees debounced changes plus 60 s heartbeats, far too coarse to
    /// align the two. Set to false to quieten it.
    private let verboseAdvertLogging = true
    private var advertsSinceLastLog = 0
    private var lastAdvertLogAt: Date?

    init(service: EarService) {
        self.service = service
        self.queue = OfflineQueue(fileURL: OfflineQueue.defaultFileURL(device: .mac))
        self.isSignedIn = service.isSignedIn
        self.signedInEmail = service.signedInEmail
        EarLog.auth.info("engine init, session restored from keychain: \(service.isSignedIn, privacy: .public)")
    }

    // MARK: - Lifecycle

    func start() {
        scanner.onAdvertisement = { [weak self] advert in
            self?.handle(advert)
        }
        scanner.start()
        startTicker()
        watchAuth()
        Task { await refreshQueueCount() }
        if isSignedIn { Task { await loadSummary() } }
    }

    /// One timer drives everything periodic: the debounce hold expiring, the
    /// silence watchdog, the heartbeat, and the live-ticking total.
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

    // MARK: - Advertisements

    private func handle(_ advert: AirPodsAdvertisement) {
        let at = Date.now
        lastAdvertisement = advert
        rawState = advert.state
        advertsSinceLastLog += 1
        watchdog.sawAdvertisement(at: at)

        if let settled = debouncer.observe(advert.state, at: at) {
            report(state: settled, advert: advert, at: at)
        }
    }

    private func tick() async {
        now = .now
        logAdvertSnapshot(at: now)

        // The final advertisement of a run can arrive before the 10 s hold is
        // up, so the candidate needs re-checking even with nothing new coming in.
        if let settled = debouncer.tick(at: now) {
            report(state: settled, advert: lastAdvertisement, at: now)
        }

        // No matching advertisement for 60 s: the case is shut or we are out of
        // range, so we genuinely do not know any more.
        if watchdog.isSilent(at: now), let settled = debouncer.forceCommit(.unknown) {
            rawState = .unknown
            report(state: settled, advert: nil, at: now)
        }

        if let last = lastHeartbeatAt, now.timeIntervalSince(last) >= heartbeatInterval {
            await sendHeartbeat()
        } else if lastHeartbeatAt == nil, isSignedIn {
            await sendHeartbeat()
        }
    }

    /// One line a second while adverts are arriving, one every five while
    /// silent. The silence lines matter as much as the rest: they show when
    /// the Mac genuinely could not see the buds.
    private func logAdvertSnapshot(at now: Date) {
        guard verboseAdvertLogging else { return }
        let heard = advertsSinceLastLog
        let quiet = heard == 0
        if let last = lastAdvertLogAt, quiet, now.timeIntervalSince(last) < 5 { return }
        advertsSinceLastLog = 0
        lastAdvertLogAt = now

        guard let a = lastAdvertisement, !quiet else {
            EarLog.adverts.info("no adverts heard")
            return
        }
        // Built on one line: a multi-line literal with trailing backslashes
        // keeps each line's indentation, which padded the log with spaces.
        let fields = [
            "ear=\(a.budsInEar)",
            "case=\(a.budsInCase)",
            "raw=\(a.state.rawValue)",
            "reported=\(reportedState.rawValue)",
            "rssi=\(a.rssi)",
            String(format: "status=0x%02X", a.status),
            String(format: "chg=0x%02X", a.chargingAndCase),
            "adverts=\(heard)",
        ].joined(separator: " ")
        EarLog.adverts.info("\(fields, privacy: .public)")
    }

    // MARK: - Talking to the server

    /// A debounced state change. Every change gets a fresh event id, which is
    /// what makes a retry safe: the server ignores an id it already stored.
    private func report(state: EarState, advert: AirPodsAdvertisement?, at: Date) {
        reportedState = state
        EarLog.tracker.info("committed state \(state.rawValue, privacy: .public), buds in ear \(advert?.budsInEar ?? -1), in case \(advert?.budsInCase ?? -1)")
        let pending = PendingReport(device: .mac,
                                    source: .ble,
                                    state: state,
                                    budsInEar: advert?.budsInEar,
                                    budsInCase: advert?.budsInCase,
                                    observedAt: at,
                                    meta: metadata(for: advert))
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

    /// The heartbeat is "this Mac is still watching, and this is what it sees".
    /// It carries no event id, so it never creates history, and it is pointless
    /// to queue it: a heartbeat replayed later is a lie about the past.
    private func sendHeartbeat() async {
        guard isSignedIn else {
            EarLog.network.debug("heartbeat skipped, not signed in")
            return
        }
        lastHeartbeatAt = .now
        do {
            let fresh = try await service.reportState(
                device: .mac,
                source: .ble,
                state: debouncer.committed ?? .unknown,
                budsInEar: lastAdvertisement?.budsInEar,
                budsInCase: lastAdvertisement?.budsInCase,
                observedAt: .now,
                eventID: nil,
                meta: metadata(for: lastAdvertisement))
            EarLog.network.info("heartbeat \(self.debouncer.committed?.rawValue ?? "nil", privacy: .public), today \(fresh.inEarSeconds)s in ear, live \(fresh.trackerLive, privacy: .public)")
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
    }

    private func metadata(for advert: AirPodsAdvertisement?) -> [String: String] {
        guard let advert else { return [:] }
        return [
            "rssi": String(advert.rssi),
            "status": String(format: "0x%02X", advert.status),
            "charging": String(format: "0x%02X", advert.chargingAndCase),
        ]
    }

    // MARK: - What the menu bar shows

    /// Today's in-ear total, carried forward locally between server refreshes
    /// so the menu bar ticks instead of jumping every 60 s.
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

    /// CLAUDE.md: today's in-ear total, with a dot when the buds are in.
    var menuBarTitle: String {
        let total = displayedInEarSeconds.asHoursAndMinutes
        return isInEarNow ? "● \(total)" : total
    }

    private static func readable(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "Offline (\(urlError.code.rawValue)). Changes are being queued."
        }
        return error.localizedDescription
    }
}
