import AVFoundation
import CoreMotion
import EarCore
import Foundation
import Observation
import OSLog

/// Phase 4, step one: observe only, conclude nothing.
///
/// CLAUDE.md guesses how `CMHeadphoneMotionManager` and the audio route behave
/// when a bud leaves an ear, but those are guesses until we watch the real
/// hardware. This screen records exactly what the phone reports, with
/// timestamps, so the state mapping can be written from evidence.
///
/// Everything is also written to the unified log, so the Mac can read it live:
///   log stream --device-name "Jash's iPhone" --predicate 'subsystem == "com.jashmehta.ineartime"'
@MainActor
@Observable
final class DebugProbe: NSObject {
    struct Entry: Identifiable, Sendable {
        let id = UUID()
        let at: Date
        let kind: Kind
        let text: String

        enum Kind: String, Sendable {
            case motion, route, session, note
        }

        var clock: String {
            at.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(1)))
        }
    }

    private(set) var entries: [Entry] = []

    // Live readings, shown at the top of the screen.
    private(set) var motionIsStreaming = false
    private(set) var motionIsConnected = false
    private(set) var lastMotionUpdate: Date?
    private(set) var motionUpdateCount = 0
    private(set) var currentOutputs: [String] = []
    private(set) var airPodsRoutePresent = false
    private(set) var authorization = "not requested"

    private let motion = CMHeadphoneMotionManager()
    private var started = false

    /// Where the rules in CLAUDE.md expect the interesting moments to be, so
    /// the log is easy to read back against them.
    func start() {
        guard !started else { return }
        started = true

        authorization = Self.describe(CMHeadphoneMotionManager.authorizationStatus())
        log(.note, "probe started, motion available: \(motion.isDeviceMotionAvailable), authorization: \(authorization)")

        configureAudioSession()
        observeRouteChanges()
        readRoute(reason: "initial")
        startMotion()
    }

    // MARK: - Audio session
    //
    // `.playback` with `.mixWithOthers` is the combination that lets the app
    // keep an audio session without ever interrupting music, reels or YouTube.
    // The session has to be active for route change notifications to arrive.

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            log(.session, "audio session active, category playback + mixWithOthers")
        } catch {
            log(.session, "audio session FAILED: \(error.localizedDescription)")
        }
    }

    private func observeRouteChanges() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            // Notification is not Sendable, so pull the reason out here and
            // carry only that across. Delivery is on the main queue (queue:
            // .main above), which is what makes assumeIsolated accurate.
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = Self.describe(AVAudioSession.RouteChangeReason(rawValue: raw))
            MainActor.assumeIsolated {
                self?.readRoute(reason: reason)
            }
        }
    }

    private func readRoute(reason: String) {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        currentOutputs = outputs.map { "\($0.portName) [\($0.portType.rawValue)]" }
        let wasPresent = airPodsRoutePresent
        airPodsRoutePresent = outputs.contains { Self.looksLikeAirPods($0) }

        let list = currentOutputs.isEmpty ? "none" : currentOutputs.joined(separator: ", ")
        log(.route, "route change (\(reason)) -> \(list), airpods route: \(airPodsRoutePresent)")
        if wasPresent != airPodsRoutePresent {
            log(.note, airPodsRoutePresent ? "AirPods route APPEARED" : "AirPods route DISAPPEARED")
        }
    }

    private static func looksLikeAirPods(_ port: AVAudioSessionPortDescription) -> Bool {
        let bluetooth: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        return bluetooth.contains(port.portType)
            || port.portName.localizedCaseInsensitiveContains("airpods")
    }

    // MARK: - Headphone motion
    //
    // The claim to test: motion updates stream while a bud is in an ear and
    // stop when it is taken out.

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else {
            log(.motion, "device motion NOT available on this phone")
            return
        }
        motion.delegate = self
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let error {
                    self.log(.motion, "update error: \(error.localizedDescription)")
                    return
                }
                guard data != nil else { return }
                self.motionUpdateCount += 1
                self.lastMotionUpdate = Date()
                // Updates arrive ~25 times a second, so log only the edges.
                if !self.motionIsStreaming {
                    self.motionIsStreaming = true
                    self.log(.motion, "motion updates STARTED streaming")
                }
            }
        }
        log(.motion, "requested motion updates")
    }

    /// Called from the ticker in the view: if nothing has arrived for a second,
    /// the stream has stopped. There is no "stopped" callback, so this gap is
    /// the only way to notice.
    func checkForMotionGap(now: Date = .now) {
        guard motionIsStreaming, let last = lastMotionUpdate else { return }
        if now.timeIntervalSince(last) > 1.0 {
            motionIsStreaming = false
            log(.motion, "motion updates STOPPED (no data for >1s), total received \(motionUpdateCount)")
        }
    }

    /// A marker Jash taps so the log says what he was doing at that instant.
    func mark(_ what: String) {
        log(.note, "MARK: \(what)")
    }

    func clear() {
        entries.removeAll()
    }

    /// The whole log as text, for sharing off the phone.
    var exportText: String {
        entries.map { "\($0.clock)  [\($0.kind.rawValue)]  \($0.text)" }.joined(separator: "\n")
    }

    // MARK: - Logging

    private func log(_ kind: Entry.Kind, _ text: String) {
        let entry = Entry(at: .now, kind: kind, text: text)
        entries.insert(entry, at: 0)   // newest first, so the screen needs no scrolling
        if entries.count > 500 { entries.removeLast() }
        EarLog.tracker.info("[\(kind.rawValue, privacy: .public)] \(text, privacy: .public)")
    }

    private static func describe(_ status: CMAuthorizationStatus) -> String {
        switch status {
        case .authorized:    "authorized"
        case .denied:        "denied"
        case .restricted:    "restricted"
        case .notDetermined: "not determined"
        @unknown default:    "unknown"
        }
    }

    private static func describe(_ reason: AVAudioSession.RouteChangeReason?) -> String {
        switch reason {
        case .newDeviceAvailable:          "new device available"
        case .oldDeviceUnavailable:        "old device unavailable"
        case .categoryChange:              "category change"
        case .override:                    "override"
        case .wakeFromSleep:               "wake from sleep"
        case .noSuitableRouteForCategory:  "no suitable route"
        case .routeConfigurationChange:    "route config change"
        case .unknown:                     "unknown"
        case .none:                        "none"
        @unknown default:                  "other"
        }
    }
}

extension DebugProbe: CMHeadphoneMotionManagerDelegate {
    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        MainActor.assumeIsolated {
            motionIsConnected = true
            log(.motion, "delegate: headphones CONNECTED")
        }
    }

    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        MainActor.assumeIsolated {
            motionIsConnected = false
            motionIsStreaming = false
            log(.motion, "delegate: headphones DISCONNECTED")
        }
    }
}
