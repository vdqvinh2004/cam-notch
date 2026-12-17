import Testing
@testable import CamNotchCore

/// Counts checks and clears; its sleep waits until the test wakes it and, unlike `Task.sleep`, ignores cancellation, so a
/// follow-up woken after its cancel shows whether the scheduler itself drops it.
@MainActor
private final class Harness {
    var checks = 0, clears = 0
    var sleepers: [CheckedContinuation<Void, any Error>] = []
    lazy var scheduling = FullScreenScheduling(
        sleep: { [unowned self] _ in try await withCheckedThrowingContinuation { sleepers.append($0) } },
        check: { [unowned self] in checks += 1 }, clear: { [unowned self] in clears += 1 })

    /// Wakes every waiting follow-up without running it yet.
    func wake() {
        let woken = sleepers
        sleepers.removeAll()
        woken.forEach { $0.resume() }
    }
    /// Lets started and woken tasks run up to their next wait.
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }
}

@MainActor @Test func nothingRunsWhileHidingIsOff() async {
    let h = Harness()
    h.scheduling.setEnabled(false)
    for _ in 0..<3 { h.scheduling.switched() }
    await h.settle()
    #expect(h.checks == 0 && h.clears == 0 && h.sleepers.isEmpty)
}

@MainActor @Test func aBurstChecksEachSwitchAndFollowsUpOnce() async {
    let h = Harness()
    h.scheduling.setEnabled(true)
    #expect(h.checks == 1)          // turning on checks at once
    h.scheduling.setEnabled(true)
    #expect(h.checks == 1)          // repeating the same preference does nothing
    for _ in 0..<5 {
        h.scheduling.switched()
        await h.settle()
    }
    #expect(h.checks == 6)          // every switch keeps its immediate check
    h.wake()
    await h.settle()
    #expect(h.checks == 7)          // one follow-up, after the last switch
    await h.settle()
    #expect(h.checks == 7 && h.sleepers.isEmpty) // quiet afterwards: nothing polls
}

@MainActor @Test func aFollowUpWokenAfterItsCancelIsDropped() async {
    let h = Harness()
    h.scheduling.setEnabled(true)
    h.scheduling.switched()
    await h.settle()
    h.wake()                        // the first follow-up is due and queued behind this test...
    h.scheduling.switched()         // ...when a second switch replaces it
    await h.settle()
    #expect(h.checks == 3)          // on, two switches; no follow-up from the first
    h.wake()
    await h.settle()
    #expect(h.checks == 4)
}

@MainActor @Test func stopDropsAWaitingFollowUpAndLaterCalls() async {
    let h = Harness()
    h.scheduling.setEnabled(true)
    h.scheduling.switched()
    await h.settle()
    h.wake()
    h.scheduling.stop()             // also when the follow-up is already due
    await h.settle()
    h.scheduling.switched()
    h.scheduling.setEnabled(false)
    h.scheduling.setEnabled(true)
    await h.settle()
    #expect(h.checks == 2 && h.clears == 0 && h.sleepers.isEmpty)
}

@MainActor @Test func offThenOnClearsAndChecksAgainWithoutASwitch() async {
    let h = Harness()
    h.scheduling.setEnabled(true)
    h.scheduling.switched()
    await h.settle()
    h.wake()
    h.scheduling.setEnabled(false)  // turning off drops a follow-up even when it is due
    await h.settle()
    #expect(h.checks == 2 && h.clears == 1)
    h.scheduling.switched()
    await h.settle()
    #expect(h.checks == 2 && h.sleepers.isEmpty) // no scans while off
    h.scheduling.setEnabled(true)
    #expect(h.checks == 3)          // an already full-screen Space is found at once
}

@MainActor @Test func theRealSleepAlsoCoalesces() async throws {
    var checks = 0
    let scheduling = FullScreenScheduling(delay: .milliseconds(50), check: { checks += 1 }, clear: {})
    scheduling.setEnabled(true)
    for _ in 0..<3 { scheduling.switched() }
    try await Task.sleep(for: .milliseconds(400))
    #expect(checks == 5)            // on, three switches, one follow-up
}
