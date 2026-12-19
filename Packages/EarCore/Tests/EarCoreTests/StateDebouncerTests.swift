import Foundation
import Testing
@testable import EarCore

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

@Test("The first state has to hold for ten seconds too")
func firstStateWaits() {
    var d = StateDebouncer()
    #expect(d.observe(.inEar, at: at(0)) == nil)
    #expect(d.observe(.inEar, at: at(9)) == nil)
    #expect(d.observe(.inEar, at: at(10)) == .inEar)
    #expect(d.committed == .inEar)
}

@Test("A state that holds for ten seconds is committed once, not repeatedly")
func commitsOnce() {
    var d = StateDebouncer()
    d.observe(.inEar, at: at(0))
    #expect(d.observe(.inEar, at: at(10)) == .inEar)
    #expect(d.observe(.inEar, at: at(11)) == nil)
    #expect(d.observe(.inEar, at: at(60)) == nil)
}

@Test("A flicker shorter than ten seconds is never reported")
func shortFlickerIsIgnored() {
    var d = StateDebouncer()
    d.observe(.inEar, at: at(0))
    #expect(d.observe(.inEar, at: at(10)) == .inEar)

    // Bud wobbles out for 3 s and goes back in: nothing should be reported.
    #expect(d.observe(.outOfCase, at: at(20)) == nil)
    #expect(d.observe(.outOfCase, at: at(22)) == nil)
    #expect(d.observe(.inEar, at: at(23)) == nil)
    #expect(d.committed == .inEar)
    #expect(d.candidate == nil)
}

@Test("Switching candidate restarts the ten seconds")
func changingCandidateRestartsTheClock() {
    var d = StateDebouncer()
    d.observe(.inEar, at: at(0))
    d.observe(.inEar, at: at(10))

    #expect(d.observe(.outOfCase, at: at(20)) == nil)
    // At t=28 the out_of_case candidate is 8 s old, then it changes.
    #expect(d.observe(.inCase, at: at(28)) == nil)
    // t=38 would have been 18 s for out_of_case, but in_case is only 10 s old.
    #expect(d.observe(.inCase, at: at(38)) == .inCase)
    #expect(d.committed == .inCase)
}

@Test("A tick commits a candidate when no further advertisement arrives")
func tickCommitsAStaleCandidate() {
    var d = StateDebouncer()
    d.observe(.inEar, at: at(0))
    d.observe(.inEar, at: at(10))

    // Last advert of the run says in_case, then the buds go quiet.
    #expect(d.observe(.inCase, at: at(30)) == nil)
    #expect(d.tick(at: at(39)) == nil)
    #expect(d.tick(at: at(40)) == .inCase)
    #expect(d.tick(at: at(41)) == nil)   // nothing left to commit
}

@Test("The silence watchdog bypasses the hold time")
func forceCommitSkipsTheWait() {
    var d = StateDebouncer()
    d.observe(.inEar, at: at(0))
    d.observe(.inEar, at: at(10))

    #expect(d.forceCommit(.unknown) == .unknown)
    #expect(d.committed == .unknown)
    // Forcing the state we are already in reports nothing.
    #expect(d.forceCommit(.unknown) == nil)
}

@Test("A zero hold time commits immediately, for tests and manual entry")
func zeroHoldCommitsImmediately() {
    var d = StateDebouncer(holdFor: 0)
    #expect(d.observe(.inEar, at: at(0)) == .inEar)
    #expect(d.observe(.inCase, at: at(1)) == .inCase)
}

// MARK: - Silence watchdog

@Test("Silence is only declared after sixty quiet seconds")
func silenceAfterSixtySeconds() {
    var w = SilenceWatchdog()
    // Nothing heard yet is not the same as having gone quiet.
    #expect(w.isSilent(at: at(0)) == false)

    w.sawAdvertisement(at: at(0))
    #expect(w.isSilent(at: at(59)) == false)
    #expect(w.isSilent(at: at(60)) == true)

    w.sawAdvertisement(at: at(70))
    #expect(w.isSilent(at: at(100)) == false)
    #expect(w.isSilent(at: at(130)) == true)
}

@Test("Lid close: in_case is reported, then unknown sixty seconds later")
func lidCloseSequence() {
    var d = StateDebouncer()
    var w = SilenceWatchdog()

    // Buds in the case with the lid open.
    for s in stride(from: 0.0, through: 10.0, by: 1.0) {
        w.sawAdvertisement(at: at(s))
        d.observe(.inCase, at: at(s))
    }
    #expect(d.committed == .inCase)

    // Lid closes at t=10: broadcasts stop dead.
    #expect(w.isSilent(at: at(69)) == false)
    #expect(w.isSilent(at: at(70)) == true)
    #expect(d.forceCommit(.unknown) == .unknown)
}
