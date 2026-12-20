import AVFoundation
import CoreMotion
import EarCore
import Foundation
import Observation
import OSLog

/// Turns headphone motion and the audio route into an `EarState`.
///
/// The mapping is the one verified on the real device on 20 Dec 2026; the
/// evidence is in docs/PHASE4_FINDINGS.md. In short: motion streams at about
/// 50 packets a second whenever the buds are worn, and stops within roughly
/// 1.5 s of taking them out, whether they go on a desk, into a pocket or into
/// the case. Those three are indistinguishable from the phone, so none of them
/// is ever reported as `in_case` here. That stays the Mac's job.
@MainActor
@Observable
final class EarMonitor: NSObject {
    private(set) var state: EarState = .unknown
    private(set) var motionIsStreaming = false
    private(set) var airPodsRoutePresent = false
    private(set) var authorization = CMHeadphoneMotionManager.authorizationStatus()
    private(set) var lastChangeAt: Date?

    /// Raised when the state changes, so the engine can debounce and report.
    var onChange: ((EarState) -> Void)?

    private let motion = CMHeadphoneMotionManager()
    private let silence = SilentAudio()
    private var lastMotionUpdate: Date?
    private var started = false

    /// Motion arrives ~50 times a second, so a gap longer than this means it
    /// has stopped. CoreMotion gives no "stopped" callback, so the gap is the
    /// only way to notice.
    private let motionGap: TimeInterval = 1.0

    var isKeepAlivePlaying: Bool { silence.isPlaying }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        silence.start()
        observeRouteChanges()
        readRoute()
        startMotion()
        EarLog.tracker.info("ear monitor started, authorization \(self.authorization.rawValue)")
    }

    /// Driven once a second by the engine's ticker: notices the motion gap and
    /// picks up a permission granted while the app was already running.
    func tick(now: Date = .now) {
        let fresh = CMHeadphoneMotionManager.authorizationStatus()
        if fresh != authorization {
            EarLog.tracker.info("motion authorization changed to \(fresh.rawValue)")
            authorization = fresh
            // Updates requested before permission existed never deliver.
            if fresh == .authorized { restartMotion() }
        }

        // The route can change without a notification arriving, so poll it too.
        readRoute()

        if motionIsStreaming, let last = lastMotionUpdate, now.timeIntervalSince(last) > motionGap {
            motionIsStreaming = false
            recomputeState()
        }
    }

    // MARK: - Motion

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else {
            EarLog.tracker.error("headphone device motion not available")
            return
        }
        motion.delegate = self
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let error {
                    EarLog.tracker.error("motion error: \(error.localizedDescription, privacy: .public)")
                    return
                }
                guard data != nil else { return }
                self.lastMotionUpdate = Date()
                if !self.motionIsStreaming {
                    self.motionIsStreaming = true
                    self.recomputeState()
                }
            }
        }
    }

    private func restartMotion() {
        motion.stopDeviceMotionUpdates()
        startMotion()
    }

    // MARK: - Route

    private func observeRouteChanges() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Notification is not Sendable, and nothing in it is needed here:
            // the current route is read fresh instead of trusted from the note.
            MainActor.assumeIsolated { self?.readRoute() }
        }
    }

    private func readRoute() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let present = outputs.contains { Self.looksLikeAirPods($0) }
        guard present != airPodsRoutePresent else { return }
        airPodsRoutePresent = present
        recomputeState()
    }

    private static func looksLikeAirPods(_ port: AVAudioSessionPortDescription) -> Bool {
        let bluetooth: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        return bluetooth.contains(port.portType)
    }

    // MARK: - The mapping

    /// Every rule in CLAUDE.md's iPhone section, as a plain 2x2.
    private func recomputeState() {
        let fresh: EarState
        switch (motionIsStreaming, airPodsRoutePresent) {
        case (true, true):
            fresh = .inEar
        case (true, false):
            // Motion without a route: the audio went to another device while
            // the buds stayed in. Reported as unknown so this phone does not
            // end a session it can no longer see the whole of.
            fresh = .unknown
        case (false, true):
            // The route outlived the motion. Never once seen in testing, but
            // it is the only shape that could honestly mean out of the case.
            fresh = .outOfCase
        case (false, false):
            // Buds out. A desk, a pocket and the case all look exactly like
            // this from here, so we claim nothing and let the Mac decide.
            fresh = .unknown
        }

        guard fresh != state else { return }
        state = fresh
        lastChangeAt = .now
        EarLog.tracker.info("phone sees \(fresh.rawValue, privacy: .public) (motion \(self.motionIsStreaming), route \(self.airPodsRoutePresent))")
        onChange?(fresh)
    }
}

// MARK: - CMHeadphoneMotionManagerDelegate

extension EarMonitor: CMHeadphoneMotionManagerDelegate {
    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        MainActor.assumeIsolated { EarLog.tracker.debug("headphones connected") }
    }

    /// Deliberately does not touch `motionIsStreaming`. Whether data is
    /// actually flowing is decided only by the gap detector in `tick`; the
    /// delegate fires either side of brief reconnects and would otherwise
    /// produce a burst of state changes that never happened.
    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        MainActor.assumeIsolated { EarLog.tracker.debug("headphones disconnected") }
    }
}
