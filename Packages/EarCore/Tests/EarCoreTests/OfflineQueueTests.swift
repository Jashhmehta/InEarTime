import Foundation
import Testing
@testable import EarCore

private func tempQueueURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("ineartime-queue-\(UUID().uuidString).json")
}

private func report(_ state: EarState, secondsAgo: Int = 0) -> PendingReport {
    PendingReport(device: .mac, source: .ble, state: state,
                  observedAt: Date(timeIntervalSince1970: 1_766_200_000 - Double(secondsAgo)))
}

@Test("Queued reports survive being written to disk and read back")
func queuePersistsAcrossInstances() async throws {
    let url = tempQueueURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let first = OfflineQueue(fileURL: url)
    await first.enqueue(report(.inEar, secondsAgo: 300))
    await first.enqueue(report(.inCase, secondsAgo: 60))
    #expect(await first.count == 2)

    // A fresh instance, as if the app had been restarted.
    let second = OfflineQueue(fileURL: url)
    let items = await second.pending()
    #expect(items.count == 2)
    #expect(items[0].state == .inEar)
    #expect(items[1].state == .inCase)
    #expect(items[0].observedAt == report(.inEar, secondsAgo: 300).observedAt)
}

@Test("Flushing sends everything in order and empties the queue")
func flushSendsInOrder() async throws {
    let url = tempQueueURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let queue = OfflineQueue(fileURL: url)
    await queue.enqueue(report(.inEar, secondsAgo: 300))
    await queue.enqueue(report(.outOfCase, secondsAgo: 200))
    await queue.enqueue(report(.inCase, secondsAgo: 100))

    let seen = Recorder()
    let sent = await queue.flush { await seen.add($0.state) }
    #expect(sent == 3)
    #expect(await seen.states == [.inEar, .outOfCase, .inCase])
    #expect(await queue.count == 0)
}

@Test("A failure mid-flush keeps that report and everything after it")
func flushStopsAtFirstFailure() async throws {
    let url = tempQueueURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let queue = OfflineQueue(fileURL: url)
    await queue.enqueue(report(.inEar, secondsAgo: 300))
    await queue.enqueue(report(.outOfCase, secondsAgo: 200))
    await queue.enqueue(report(.inCase, secondsAgo: 100))

    struct Offline: Error {}
    let seen = Recorder()
    let sent = await queue.flush { r in
        if r.state == .outOfCase { throw Offline() }
        await seen.add(r.state)
    }
    #expect(sent == 1)
    #expect(await seen.states == [.inEar])

    // The failed one is still first, so order is preserved on the next try.
    let left = await queue.pending()
    #expect(left.map(\.state) == [.outOfCase, .inCase])

    // And it survived to disk, so a crash would not lose it.
    let reopened = await OfflineQueue(fileURL: url).pending()
    #expect(reopened.map(\.state) == [.outOfCase, .inCase])
}

@Test("An overflowing queue drops the stalest reports, not the newest")
func queueOverflowDropsOldest() async throws {
    let url = tempQueueURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let queue = OfflineQueue(fileURL: url, maxItems: 3)
    for i in 0..<5 {
        await queue.enqueue(PendingReport(device: .mac, source: .ble, state: .inEar,
                                          observedAt: Date(timeIntervalSince1970: Double(i))))
    }
    let items = await queue.pending()
    #expect(items.count == 3)
    #expect(items.map { Int($0.observedAt.timeIntervalSince1970) } == [2, 3, 4])
}

@Test("A missing or corrupt queue file reads as empty instead of crashing")
func corruptFileIsTolerated() async throws {
    let url = tempQueueURL()
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("not json at all".utf8).write(to: url)

    let queue = OfflineQueue(fileURL: url)
    #expect(await queue.count == 0)
    await queue.enqueue(report(.inEar))
    #expect(await queue.count == 1)
}

/// Collects what the fake sender saw, safely across concurrency domains.
private actor Recorder {
    var states: [EarState] = []
    func add(_ s: EarState) { states.append(s) }
}
