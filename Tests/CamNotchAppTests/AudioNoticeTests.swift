import Foundation
import Testing
@testable import CamNotch

@Test @MainActor func routeInitializationDoesNotBecomeVolumeGesture() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(defaults: defaults, trayFile: directory.appendingPathComponent("tray.json"))
    let old = AudioOutput(id: 1, uid: "old", name: "Fixture speakers")
    let new = AudioOutput(id: 2, uid: "new", name: "Fixture headphones")
    let time = Date(timeIntervalSince1970: 30_000)
    let speakers = AudioState(output: old, volume: 0.4, muted: false)
    let pending = AudioState(output: new)
    let known = AudioState(output: new, volume: 0.6, muted: false)
    model.handleAudioChange(previous: speakers, current: pending, at: time)
    #expect(model.notices.current?.kind == .audioOutput)
    model.handleAudioChange(previous: pending, current: known, at: time.addingTimeInterval(0.1))
    #expect(model.notices.current?.kind == .audioOutput)
    let synchronized = AudioState(output: new, volume: 0.65, muted: false)
    model.handleAudioChange(previous: known, current: synchronized, at: time.addingTimeInterval(0.3))
    #expect(model.notices.current?.kind == .audioOutput)
    // Even a late first readable level is a baseline, not a gesture.
    model.handleAudioChange(previous: pending, current: known, at: time.addingTimeInterval(1.5))
    #expect(model.notices.current?.kind == .audioOutput)
    let adjusted = AudioState(output: new, volume: 0.7, muted: false)
    model.handleAudioChange(previous: synchronized, current: adjusted, at: time.addingTimeInterval(2))
    #expect(model.notices.current?.kind == .volume)
    #expect(abs((model.notices.current?.level?.value ?? 0) - 0.7) < 0.0001)
    let muted = AudioState(output: new, volume: 0.7, muted: true)
    model.handleAudioChange(previous: adjusted, current: muted, at: time.addingTimeInterval(3))
    #expect(model.notices.current?.level?.muted == true)
    model.soundNoticesEnabled = false
    let noticeID = model.notices.current?.id
    model.handleAudioChange(previous: muted, current: adjusted, at: time.addingTimeInterval(4))
    #expect(model.notices.current?.id == noticeID)
    model.soundNoticesEnabled = true
    // Removal may briefly expose no output before the built-in route becomes readable.
    model.handleAudioChange(previous: adjusted, current: AudioState(), at: time.addingTimeInterval(5))
    model.handleAudioChange(previous: AudioState(), current: speakers, at: time.addingTimeInterval(5.1))
    #expect(model.notices.current?.kind == .audioOutput)
    #expect(model.notices.current?.message == "Fixture speakers")
    let restoredID = model.notices.current?.id
    // A temporary outage of the same route must not invent a second output switch.
    model.handleAudioChange(previous: speakers, current: AudioState(), at: time.addingTimeInterval(6))
    model.handleAudioChange(previous: AudioState(), current: speakers, at: time.addingTimeInterval(6.1))
    #expect(model.notices.current?.id == restoredID)
}
