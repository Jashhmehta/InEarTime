import Foundation
import Observation

/// Walks through the verification steps one at a time.
///
/// The free-form mark buttons let two runs get tapped faster than the physical
/// actions could happen, which made the log impossible to line up against
/// reality. Here each step must be read, performed, and then held for
/// `dwell` seconds before the next one unlocks.
@MainActor
@Observable
final class GuidedTest {
    struct Step: Sendable {
        let instruction: String
        /// What we are trying to learn, shown under the instruction.
        let watching: String
    }

    static let steps: [Step] = [
        .init(instruction: "Put BOTH buds in your ears.",
              watching: "Baseline: motion should flow steadily."),
        .init(instruction: "Take the LEFT bud out. Keep the right one in your ear.",
              watching: "THE KEY STEP: does motion keep flowing from the bud still in?"),
        .init(instruction: "Take the RIGHT bud out too. Hold both in your hand, NOT in the case.",
              watching: "Motion should stop, but the AirPods audio route should remain."),
        .init(instruction: "Put both buds in the case. Leave the lid OPEN.",
              watching: "Does the route drop here, or only when the lid shuts?"),
        .init(instruction: "Close the lid.",
              watching: "Route should disappear once broadcasting stops."),
        .init(instruction: "Open the case and put both buds back in your ears.",
              watching: "Everything should come back."),
        .init(instruction: "Play a video on YouTube or Instagram, with the buds in.",
              watching: "Our silent audio session must NOT interrupt or duck it."),
    ]

    /// Long enough that each step is clearly separated in the log.
    let dwell: TimeInterval = 15

    private(set) var index = 0
    private(set) var startedCurrentStep: Date?
    private(set) var isFinished = false

    var current: Step? { Self.steps[safe: index] }

    /// Seconds still to wait before the next step unlocks.
    func remainingDwell(now: Date = .now) -> Int {
        guard let startedCurrentStep else { return 0 }
        return max(0, Int(dwell - now.timeIntervalSince(startedCurrentStep).rounded(.down)))
    }

    var canAdvance: Bool { startedCurrentStep != nil && remainingDwell() == 0 }

    /// Called when Jash has performed the current step.
    func beginDwell(onLog: (String) -> Void) {
        guard let step = current, startedCurrentStep == nil else { return }
        startedCurrentStep = .now
        onLog("STEP \(index + 1) DONE: \(step.instruction)")
    }

    func advance(onLog: (String) -> Void) {
        guard canAdvance else { return }
        startedCurrentStep = nil
        index += 1
        if let next = current {
            onLog("STEP \(index + 1) BEGINS: \(next.instruction)")
        } else {
            isFinished = true
            onLog("ALL STEPS FINISHED")
        }
    }

    func restart(onLog: (String) -> Void) {
        index = 0
        startedCurrentStep = nil
        isFinished = false
        onLog("TEST RESTARTED")
        if let first = current { onLog("STEP 1 BEGINS: \(first.instruction)") }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
