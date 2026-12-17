import Foundation
import Synchronization
import Testing
@testable import CamNotch

@MainActor @Test func callAndCaptureTimesStartWhenFirstSeen() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    provider.apply(CaptureState(microphone: ["com.google.Chrome"]), at: start)
    #expect(provider.call == nil)
    #expect(provider.captureSince == start)

    // The same capture continuing keeps its start; Zoom joining makes it a call.
    provider.apply(CaptureState(microphone: ["com.google.Chrome", "us.zoom.xos"], camera: true), at: start + 10)
    #expect(provider.captureSince == start)
    #expect(provider.call?.app == "us.zoom.xos")
    #expect(provider.call?.since == start + 10)

    provider.apply(CaptureState(microphone: [], screen: true), at: start + 20)
    #expect(provider.call == nil)
    #expect(provider.captureSince == nil)
    #expect(provider.screenSince == start + 20)

    provider.reset()
    #expect(provider.screenSince == nil)
}

@MainActor @Test func aCallKeepsItsStartAcrossARestart() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let start = Date(timeIntervalSince1970: 1_000)
    let first = CaptureProvider(resume: defaults)
    first.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true), at: start)
    first.heartbeat(at: start + 300)
    first.reset() // quitting does not end the call

    let second = CaptureProvider(resume: defaults)
    second.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true), at: start + 330)
    #expect(second.call?.since == start)
    #expect(second.captureSince == start)

    // Seen ending, the record goes: the next call starts afresh.
    second.apply(CaptureState(), at: start + 400)
    let third = CaptureProvider(resume: defaults)
    third.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start + 410)
    #expect(third.call?.since == start + 410)
}

@MainActor @Test func aCallKeepsItsStartWhenTheMicrophoneSwitches() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true), at: start)
    // Headphones connect: FaceTime lets go of the old microphone and takes the new one a moment later.
    provider.apply(CaptureState(camera: true), at: start + 300)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true), at: start + 302)
    #expect(provider.call?.since == start)
    #expect(provider.captureSince == start)

    // A call that really ended is not resumed by the next one.
    provider.apply(CaptureState(), at: start + 400)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start + 430)
    #expect(provider.call?.since == start + 430)
    #expect(provider.captureSince == start + 430)
}

private func video(_ elapsed: TimeInterval?) -> CallClockReader.Reading {
    CallClockReader.Reading(source: "com.apple.FaceTime", kind: .video, elapsed: elapsed)
}

@MainActor @Test func faceTimesOwnClockSetsTheCallStart() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    // Ringing: the microphone is taken before the call connects.
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start)
    provider.finishClock(app: "com.apple.FaceTime", reading: nil, at: start + 9)
    #expect(provider.call?.since == start)
    provider.finishClock(app: "com.apple.FaceTime", reading: video(4), at: start + 12)
    #expect(provider.call?.since == start + 8)
    // Under a second and a half off is the shown time's rounding, not a correction.
    provider.finishClock(app: "com.apple.FaceTime", reading: video(10), at: start + 18.9)
    #expect(provider.call?.since == start + 8)
    // Another app's reading does not move this call.
    provider.finishClock(app: "us.zoom.xos", reading: video(100), at: start + 20)
    #expect(provider.call?.since == start + 8)
}

@MainActor @Test func theCallItemTellsTheKindAndTheAppTheCallIsIn() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start)
    #expect(provider.callApp == "com.apple.FaceTime" && provider.callReading == nil)
    // A call through the iPhone is in Phone, and shows Phone's mark.
    let phone = CallClockReader.Reading(source: "com.apple.mobilephone", kind: .phone, elapsed: 3)
    provider.finishClock(app: "com.apple.FaceTime", reading: phone, at: start + 5)
    #expect(provider.callApp == "com.apple.mobilephone" && provider.callMark == "com.apple.mobilephone")
    // A moment without the item keeps the kind.
    provider.finishClock(app: "com.apple.FaceTime", reading: nil, at: start + 8)
    #expect(provider.callReading?.kind == .phone)
    // A FaceTime audio call is in Phone but shows FaceTime's mark.
    provider.apply(CaptureState(), at: start + 20)
    #expect(provider.callReading == nil)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start + 40)
    provider.finishClock(app: "com.apple.FaceTime", reading: .init(source: "com.apple.mobilephone", kind: .audio, elapsed: nil), at: start + 41)
    #expect(provider.callApp == "com.apple.mobilephone" && provider.callMark == "com.apple.FaceTime")
}

@MainActor @Test func aCallPlacedSecondsAfterTheLastIsANewCall() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start)
    provider.apply(CaptureState(), at: start + 240)
    // Seen on macOS 27: a FaceTime audio call dialled 11 s after a video call ended.
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start + 251)
    #expect(provider.call?.since == start + 251)
}

@MainActor @Test func aCallIsRingingUntilItsItemShowsATime() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"]), at: start)
    #expect(!provider.callRinging) // nothing read yet: the time runs, as without Accessibility
    provider.finishClock(app: "com.apple.FaceTime", reading: .init(source: "com.apple.mobilephone", kind: .phone, elapsed: nil, ringing: true), at: start + 1)
    #expect(provider.callRinging)
    provider.finishClock(app: "com.apple.FaceTime", reading: .init(source: "com.apple.mobilephone", kind: .phone, elapsed: 0), at: start + 9)
    #expect(!provider.callRinging && provider.call?.since == start + 9)
    // An item that is a bare button never shows a time: it is not taken for ringing.
    provider.finishClock(app: "com.apple.FaceTime", reading: .init(source: "com.apple.mobilephone", kind: .audio, elapsed: nil), at: start + 10)
    #expect(!provider.callRinging)
}

@MainActor @Test func aVideoCallRingsUntilFaceTimeTakesTheMicrophone() {
    let provider = CaptureProvider()
    let start = Date(timeIntervalSince1970: 1_000)
    // Seen on macOS 27: the camera runs from dialling, the microphone only from the answer 13 s later.
    provider.apply(CaptureState(camera: true, calling: "com.apple.FaceTime"), at: start)
    #expect(provider.call?.app == "com.apple.FaceTime" && provider.callRinging)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true, calling: "com.apple.FaceTime"), at: start + 13)
    #expect(!provider.callRinging && provider.call?.since == start + 13)
    // Headphones connecting mid-call (FaceTime still in front) do not restart it.
    provider.apply(CaptureState(camera: true, calling: "com.apple.FaceTime"), at: start + 60)
    provider.apply(CaptureState(microphone: ["com.apple.FaceTime"], camera: true, calling: "com.apple.FaceTime"), at: start + 62)
    #expect(!provider.callRinging && provider.call?.since == start + 13)
    // Hanging up before an answer ends it.
    provider.apply(CaptureState(), at: start + 100)
    provider.apply(CaptureState(camera: true, calling: "com.apple.FaceTime"), at: start + 200)
    provider.apply(CaptureState(), at: start + 205)
    #expect(provider.call == nil && !provider.callRinging)
}

/// Counts the system reads a provider makes; the readers are fakes, so no device, screen or audio API is called.
private final class Reads: Sendable {
    let screen = Mutex(0), devices = Mutex(0), screenOn = Mutex(true)
    var counts: (screen: Int, devices: Int) { (screen.withLock { $0 }, devices.withLock { $0 }) }
}

@MainActor private func counted(_ reads: Reads, microphone: [String] = ["us.zoom.xos"]) -> CaptureProvider {
    let provider = CaptureProvider()
    provider.screenReader = { reads.screen.withLock { $0 += 1 }; return reads.screenOn.withLock { $0 } }
    provider.deviceReader = { _ in reads.devices.withLock { $0 += 1 }; return CaptureState(microphone: microphone) }
    return provider
}

/// Waits for `refresh`'s detached read to land; bounded so a wedged read fails instead of hanging.
@MainActor private func settle(_ done: () -> Bool) async {
    for _ in 0..<1_000 where !done() { try? await Task.sleep(for: .milliseconds(2)) }
}

@Suite @MainActor struct CaptureProviderScreenGateTests {
    @Test func screenOffWithCallsOnReadsNoScreen() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.watchesScreen = false
        provider.refresh() // startup: the combined read
        for tick in 1...60 where tick.isMultiple(of: 2) { provider.refreshScreen() } // a minute of the 2 s cadence
        await settle { provider.call != nil }
        #expect(provider.call?.app == "us.zoom.xos") // the call still shows
        #expect(!provider.state.screen && provider.screenSince == nil)
        #expect(reads.counts == (0, 1)) // was 30 periodic + 1 combined screen reads
    }

    @Test func screenOnKeepsEveryRead() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.refresh()
        await settle { provider.call != nil }
        #expect(provider.state.screen && provider.screenSince != nil)
        for tick in 1...60 where tick.isMultiple(of: 2) { provider.refreshScreen() }
        #expect(reads.counts == (31, 1))
        reads.screenOn.withLock { $0 = false }
        provider.refreshScreen()
        #expect(!provider.state.screen && provider.screenSince == nil && reads.counts == (32, 1))
    }

    @Test func turningScreenOffDropsItAndOnDoesNotRestoreIt() {
        let reads = Reads()
        let provider = counted(reads)
        let start = Date(timeIntervalSince1970: 1_000)
        provider.apply(CaptureState(microphone: ["us.zoom.xos"], screen: true), at: start)
        provider.watchesScreen = false
        #expect(!provider.state.screen && provider.screenSince == nil) // at once, not at the next read
        #expect(provider.call?.app == "us.zoom.xos" && provider.call?.since == start)
        provider.refreshScreen()
        #expect(reads.counts == (0, 0))
        provider.watchesScreen = true
        #expect(!provider.state.screen && provider.screenSince == nil) // nothing old comes back
        provider.refreshScreen() // the next 2 s check reads it afresh
        #expect(provider.state.screen && provider.screenSince.map { $0 > start } == true && reads.counts == (1, 0))
    }

    // The toggles below run in the same main-actor turn as `refresh`, so they always land before its result does.

    @Test func aReadBegunBeforeOffThenOnKeepsTheCallButNotTheScreen() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.refresh() // begun while on: its screen sample belongs to the old session
        provider.watchesScreen = false
        provider.watchesScreen = true
        await settle { provider.call != nil }
        #expect(provider.call?.app == "us.zoom.xos") // the device part still lands
        #expect(!provider.state.screen && provider.screenSince == nil) // the stale screen part does not
        provider.refreshScreen() // the next 2 s check is a fresh sample and is taken
        #expect(provider.state.screen && provider.screenSince != nil)
    }

    @Test func aReadBegunBeforeOffKeepsTheCallButNotTheScreen() async {
        let provider = counted(Reads())
        provider.refresh()
        provider.watchesScreen = false
        await settle { provider.call != nil }
        #expect(provider.call?.app == "us.zoom.xos" && !provider.state.screen && provider.screenSince == nil)
    }

    @Test func settingTheSameValueKeepsTheRead() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.refresh()
        provider.watchesScreen = true // no change: the read's screen sample stays valid
        await settle { provider.call != nil }
        #expect(provider.state.screen && provider.screenSince != nil && reads.counts == (1, 1))
    }

    @Test func resetDuringAReadDoesNotBringItBack() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.refresh()
        provider.reset() // monitoring stops; the read already started runs to the end but is dropped
        await settle { reads.counts.devices == 1 && reads.counts.screen == 1 }
        for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(2)) } // bounded wait for its main-actor hop
        #expect(provider.call == nil && !provider.state.screen && provider.screenSince == nil)
        provider.refresh() // not stuck reading
        await settle { provider.call != nil }
        #expect(provider.call?.app == "us.zoom.xos" && provider.state.screen && reads.counts == (2, 2))
    }

    @Test func readsQueuedWhileScreenIsOffDoNotWedge() async {
        let reads = Reads()
        let provider = counted(reads)
        provider.watchesScreen = false
        provider.refresh()
        provider.refresh() // arrives while the first is under way: queued as one more read
        provider.refreshScreen()
        await settle { reads.counts.devices == 2 }
        await settle { provider.call != nil }
        provider.refresh() // not stuck reading
        await settle { reads.counts.devices == 3 }
        #expect(reads.counts == (0, 3))
        #expect(!provider.state.screen && provider.call?.app == "us.zoom.xos")
    }
}
