import Foundation
import Testing
@testable import CamNotchCore

private let epoch = Date(timeIntervalSince1970: 40_000)

@Test func connectionFinishesBeforeQueuedOutputGetsItsOwnDisplayInterval() throws {
    var state = NoticeState()
    let connection = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    let output = state.show(title: "Audio output", message: "Fixture", now: epoch.addingTimeInterval(0.2), duration: 2, kind: .audioOutput)
    #expect(state.current?.id == connection)
    state.expire(at: epoch.addingTimeInterval(4.9))
    #expect(state.current?.id == connection)
    state.expire(at: epoch.addingTimeInterval(5.2))
    #expect(state.current?.id == output)
    #expect(state.current?.deadline == epoch.addingTimeInterval(7.2))
    state.expire(at: epoch.addingTimeInterval(7.2))
    #expect(state.current == nil)
}

@Test func connectionPreemptsOutputButResumesRemainingOutputTime() {
    var state = NoticeState()
    let output = state.show(title: "Audio output", message: "Fixture", now: epoch, duration: 2, kind: .audioOutput)
    _ = state.show(title: "Connected", message: "", now: epoch.addingTimeInterval(0.5), duration: 5, kind: .connectivity)
    #expect(state.current?.kind == .connectivity)
    state.expire(at: epoch.addingTimeInterval(5.5))
    #expect(state.current?.id == output)
    #expect(state.current?.deadline == epoch.addingTimeInterval(7))
}

@Test func queuedOutputCoalescesAndStillYieldsToUrgentNotices() {
    var state = NoticeState()
    _ = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    _ = state.show(title: "Output A", message: "", now: epoch, duration: 2, kind: .audioOutput)
    let latest = state.show(title: "Output B", message: "", now: epoch.addingTimeInterval(1), duration: 2, kind: .audioOutput)
    _ = state.show(title: "Low battery", message: "", now: epoch.addingTimeInterval(2), duration: 8, kind: .battery)
    #expect(state.current?.kind == .battery)
    state.expire(at: epoch.addingTimeInterval(10))
    #expect(state.current?.id == latest)
    #expect(state.current?.deadline == epoch.addingTimeInterval(12))
    state.expire(at: epoch.addingTimeInterval(12))
    #expect(state.current == nil)
}

@Test func queuedOutputExpiresAcrossLongGapsAndCanBeDismissedByIdentity() throws {
    var state = NoticeState()
    _ = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    let output = state.show(title: "Output", message: "", now: epoch, duration: 2, kind: .audioOutput)
    state.dismiss(id: try #require(output), at: epoch.addingTimeInterval(1))
    state.expire(at: epoch.addingTimeInterval(5))
    #expect(state.current == nil)
    _ = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    _ = state.show(title: "Output", message: "", now: epoch, duration: 2, kind: .audioOutput)
    state.expire(at: epoch.addingTimeInterval(60))
    #expect(state.current == nil)
}

private func device(_ name: String) -> ConnectedPeripheral { ConnectedPeripheral(id: name, name: name) }

@Test func outputOfTheDeviceJustConnectedIsNotAnnouncedTwice() {
    var state = NoticeState()
    let pods = device("AirPods Pro")
    // The output switched first: the connection replaces it instead of queueing it behind.
    _ = state.show(title: "Audio output", message: "", now: epoch, duration: 2, audioOutput: AudioOutputNotice(name: "AirPods Pro"))
    _ = state.show(title: "Connected", message: "", now: epoch.addingTimeInterval(0.5), duration: 5,
                   connection: ConnectivityChange(device: pods, connected: true))
    // The output switched after: nothing more to show.
    let late = state.show(title: "Audio output", message: "", now: epoch.addingTimeInterval(1), duration: 2,
                          audioOutput: AudioOutputNotice(name: "AirPods Pro"))
    #expect(late == nil)
    state.expire(at: epoch.addingTimeInterval(5.6))
    #expect(state.current == nil)
    // Another output still queues behind the connection.
    _ = state.show(title: "Connected", message: "", now: epoch.addingTimeInterval(10), duration: 5,
                   connection: ConnectivityChange(device: pods, connected: true))
    let other = state.show(title: "Audio output", message: "", now: epoch.addingTimeInterval(10), duration: 2,
                           audioOutput: AudioOutputNotice(name: "Studio Display"))
    state.expire(at: epoch.addingTimeInterval(15.1))
    #expect(state.current?.id == other)
}

@Test func arrivingDeviceIsKnownBeforeItsConnectionIsAnnounced() {
    var changes = ConnectivityChanges()
    let pods = device("AirPods Pro")
    _ = changes.observe([], at: epoch)
    _ = changes.observe([pods], at: epoch.addingTimeInterval(0.5))
    #expect(changes.arriving(pods.id))
    _ = changes.observe([pods], at: epoch.addingTimeInterval(1.6))
    #expect(!changes.arriving(pods.id))
}

@Test func compactNoticesKeepWhatTheyAnnounce() {
    var state = NoticeState()
    _ = state.show(title: "Muted", message: "", now: epoch, duration: 1.5, kind: .volume, active: true)
    #expect(state.current?.compact == true && state.current?.active == true)
    _ = state.show(title: "Volume", message: "", now: epoch, duration: 1.5, level: NoticeLevel(kind: .volume, value: 0.5))
    #expect(state.current?.compact == false) // the level bar keeps its row
    var files = NoticeState()
    _ = files.show(title: "Download finished", message: "", now: epoch, duration: 3, kind: .transfer,
                   url: URL(string: "https://example.invalid/file.zip"))
    #expect(files.current?.compact == true && files.current?.url == nil) // only a file is shown in Finder
}
