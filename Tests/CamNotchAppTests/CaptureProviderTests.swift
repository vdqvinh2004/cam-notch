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
