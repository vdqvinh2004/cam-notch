import Foundation
import Testing
@testable import CamNotch

/// A fake decoder that records starts and concurrency, then waits until the test releases it. Output: the first byte.
private final class GatedDecoder: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var startedValues: [UInt8] = []
    private var activeCount = 0
    private var maxActiveCount = 0
    private var finishedCount = 0

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    var started: [UInt8] { locked { startedValues } }
    var maxActive: Int { locked { maxActiveCount } }
    var finished: Int { locked { finishedCount } }
    var waiting: Int { locked { waiters.count } }

    func decode(_ data: Data) async -> UInt8? {
        locked { startedValues.append(data[data.startIndex]); activeCount += 1; maxActiveCount = max(maxActiveCount, activeCount) }
        await withCheckedContinuation { continuation in locked { waiters.append(continuation) } }
        locked { activeCount -= 1; finishedCount += 1 }
        return data[data.startIndex]
    }

    func releaseAll() {
        let all = locked { let all = waiters; waiters = []; return all }
        all.forEach { $0.resume() }
    }
}

private struct Timeout: Error { let what: String }

/// Waits for work on other threads to reach a state; fails instead of hanging.
@MainActor private func until(_ what: String, _ condition: () -> Bool) async throws {
    for _ in 0..<2_000 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(1))
    }
    throw Timeout(what: what)
}

@MainActor private final class Harness {
    let decoder = GatedDecoder()
    let scheduler: ArtworkScheduler<UInt8>
    var delivered: [UInt8?] = []

    init() {
        let decoder = decoder
        scheduler = ArtworkScheduler { await decoder.decode($0) }
        scheduler.deliver = { [unowned self] in self.delivered.append($0) }
    }

    /// Releases the decode in flight and waits until the scheduler has handled its result.
    func finishDecode() async throws {
        let done = decoder.finished + 1
        try await until("a decode waiting") { decoder.waiting == 1 }
        decoder.releaseAll()
        try await until("decode finished") { decoder.finished == done }
        try await until("result handled") { !scheduler.running || decoder.started.count > done }
    }
}

private func art(_ byte: UInt8) -> Data { Data([byte, 0xFF]) }

@Test @MainActor func burstRunsOneDecodeThenOnlyTheNewest() async throws {
    let h = Harness()
    for byte in UInt8(1)...20 { h.scheduler.show(art(byte)) }
    try await until("first start") { h.decoder.started.count == 1 }
    try await h.finishDecode()
    try await h.finishDecode()
    #expect(h.decoder.started == [1, 20])
    #expect(h.decoder.maxActive == 1)
    #expect(h.delivered == [20])
    #expect(!h.scheduler.running)
}

@Test @MainActor func latestWinsAndStaleResultIsDropped() async throws {
    let h = Harness()
    h.scheduler.show(art(1))
    h.scheduler.show(art(2))
    try await h.finishDecode()
    #expect(h.delivered == [])
    try await h.finishDecode()
    #expect(h.delivered == [2])
    // Going back to the shown artwork while a newer one decodes keeps the display and drops the newer result.
    h.scheduler.show(art(3))
    h.scheduler.show(art(2))
    try await h.finishDecode()
    #expect(h.delivered == [2])
    #expect(h.decoder.started == [1, 2, 3])
}

@Test @MainActor func clearingDropsInFlightAndPendingWork() async throws {
    let h = Harness()
    h.scheduler.show(art(1))
    h.scheduler.show(art(2))
    h.scheduler.show(nil)
    #expect(h.delivered == [nil])
    try await h.finishDecode()
    #expect(h.delivered == [nil])
    #expect(h.decoder.started == [1])
    #expect(!h.scheduler.running)
}

@Test @MainActor func stopForgetsQueuedWorkAndClearsADisplayStillWaiting() async throws {
    let h = Harness()
    h.scheduler.show(art(1))
    try await h.finishDecode()
    h.scheduler.show(art(2))
    h.scheduler.show(art(3))
    h.scheduler.cancel()
    #expect(h.delivered == [1, nil])
    try await h.finishDecode()
    #expect(h.delivered == [1, nil])
    #expect(h.decoder.started == [1, 2])
    #expect(!h.scheduler.running)
    // Nothing outstanding: stop keeps the shown artwork.
    h.scheduler.show(art(4))
    try await h.finishDecode()
    h.scheduler.cancel()
    #expect(h.delivered == [1, nil, 4])
}

@Test @MainActor func reconnectWithTheSameArtworkRestoresIt() async throws {
    let h = Harness()
    // Already shown: no new decode, the image stays.
    h.scheduler.show(art(1))
    try await h.finishDecode()
    h.scheduler.cancel()
    h.scheduler.show(art(1))
    #expect(h.delivered == [1])
    #expect(!h.scheduler.running)
    // Stopped mid-decode and re-sent while that decode still runs: its result is used, no second decode.
    h.scheduler.show(art(2))
    h.scheduler.cancel()
    h.scheduler.show(art(2))
    try await h.finishDecode()
    #expect(h.delivered == [1, nil, 2])
    #expect(h.decoder.started == [1, 2])
    // Stopped mid-decode and re-sent after that decode was dropped: decoded again.
    h.scheduler.show(art(3))
    h.scheduler.cancel()
    try await h.finishDecode()
    h.scheduler.show(art(3))
    try await h.finishDecode()
    #expect(h.delivered == [1, nil, 2, nil, 3])
    #expect(h.decoder.started == [1, 2, 3, 3])
    #expect(h.decoder.maxActive == 1)
}
