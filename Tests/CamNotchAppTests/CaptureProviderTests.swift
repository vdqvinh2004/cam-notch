import Foundation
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
