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

@Test func showingOutputFinishesBeforeTheConnectionGetsItsWholeInterval() {
    var state = NoticeState()
    let output = state.show(title: "Audio output", message: "Fixture", now: epoch, duration: 2, kind: .audioOutput)
    let connection = state.show(title: "Connected", message: "", now: epoch.addingTimeInterval(0.5), duration: 5, kind: .connectivity)
    #expect(state.current?.id == output)
    state.expire(at: epoch.addingTimeInterval(2))
    #expect(state.current?.id == connection)
    #expect(state.current?.deadline == epoch.addingTimeInterval(7))
}

@Test func queuedOutputCoalescesInPlaceAndUrgentNoticesGoFirst() {
    var state = NoticeState()
    _ = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    _ = state.show(title: "Output A", message: "", now: epoch, duration: 2, kind: .audioOutput)
    let latest = state.show(title: "Output B", message: "", now: epoch.addingTimeInterval(1), duration: 2, kind: .audioOutput)
    let battery = state.show(title: "Low battery", message: "", now: epoch.addingTimeInterval(2), duration: 8, kind: .battery)
    #expect(state.current?.kind == .connectivity)
    state.expire(at: epoch.addingTimeInterval(5))
    #expect(state.current?.id == battery)
    #expect(state.current?.deadline == epoch.addingTimeInterval(13))
    state.expire(at: epoch.addingTimeInterval(13))
    #expect(state.current?.id == latest)
    #expect(state.current?.deadline == epoch.addingTimeInterval(15))
    state.expire(at: epoch.addingTimeInterval(15))
    #expect(state.current == nil)
}

@Test func differentDevicesAndFilesEachGetTheirTurn() {
    var state = NoticeState()
    let pods = ConnectivityChange(device: device("AirPods Pro"), connected: true)
    let mouse = ConnectivityChange(device: device("MX Master"), connected: true)
    let first = state.show(title: "Connected", message: "", now: epoch, duration: 5, connection: pods)
    let second = state.show(title: "Connected", message: "", now: epoch, duration: 5, connection: mouse)
    // The same device again is its newer state, not a third notice.
    let gone = state.show(title: "Disconnected", message: "", now: epoch.addingTimeInterval(1), duration: 5,
                          connection: ConnectivityChange(device: device("AirPods Pro"), connected: false))
    #expect(state.current?.id == gone && first != nil)
    state.expire(at: epoch.addingTimeInterval(6))
    #expect(state.current?.id == second)
    state.expire(at: epoch.addingTimeInterval(11))
    #expect(state.current == nil)
    let a = state.show(title: "Download finished", message: "", now: epoch.addingTimeInterval(20), duration: 3, kind: .transfer,
                       url: URL(fileURLWithPath: "/tmp/a.zip"))
    let b = state.show(title: "Download finished", message: "", now: epoch.addingTimeInterval(20), duration: 3, kind: .transfer,
                       url: URL(fileURLWithPath: "/tmp/b.zip"))
    #expect(state.current?.id == a)
    state.expire(at: epoch.addingTimeInterval(23))
    #expect(state.current?.id == b)
}

@Test func hudInterruptsAnAnnouncementWhichResumesWithItsRemainingTime() {
    var state = NoticeState()
    let connection = state.show(title: "Connected", message: "", now: epoch, duration: 5, kind: .connectivity)
    _ = state.show(title: "Volume", message: "", now: epoch.addingTimeInterval(1), duration: 1.5,
                   level: NoticeLevel(kind: .volume, value: 0.5))
    #expect(state.current?.kind == .volume)
    state.expire(at: epoch.addingTimeInterval(2.5))
    #expect(state.current?.id == connection)
    #expect(state.current?.deadline == epoch.addingTimeInterval(6.5))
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

@Test func outputIsTiedToItsConnectionByAddressNotName() {
    var state = NoticeState()
    let pods = ConnectedPeripheral(id: "aa-bb-cc-dd-ee-ff", name: "Desk buds")
    _ = state.show(title: "Connected", message: "", now: epoch, duration: 5, connection: ConnectivityChange(device: pods, connected: true))
    // Its output, under another name, is already said by the connection.
    #expect(state.show(title: "Audio output", message: "", now: epoch, duration: 2,
                       audioOutput: AudioOutputNotice(name: "Buds", uid: "AA-BB-CC-DD-EE-FF:output")) == nil)
    // A different device that happens to share the name still queues.
    #expect(state.show(title: "Audio output", message: "", now: epoch, duration: 2,
                       audioOutput: AudioOutputNotice(name: "Desk buds", uid: "11-22-33-44-55-66:output")) != nil)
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

// The provider samples again 1.2 s after a change: a disconnection seen only by the next minute's poll is lost as a baseline.
@Test func disconnectionNeedsASecondSampleWithinTheWindow() {
    var changes = ConnectivityChanges()
    let pods = device("AirPods Pro")
    _ = changes.observe([pods], at: epoch)
    _ = changes.observe([pods], at: epoch.addingTimeInterval(5))
    #expect(changes.observe([], at: epoch.addingTimeInterval(6)).isEmpty)
    #expect(changes.observe([], at: epoch.addingTimeInterval(7.2)) == [ConnectivityChange(device: pods, connected: false)])
    var late = ConnectivityChanges()
    _ = late.observe([pods], at: epoch)
    _ = late.observe([pods], at: epoch.addingTimeInterval(5))
    _ = late.observe([], at: epoch.addingTimeInterval(6))
    #expect(late.observe([], at: epoch.addingTimeInterval(66)).isEmpty)
}

@Test func compactNoticesKeepWhatTheyAnnounce() {
    var state = NoticeState()
    _ = state.show(title: "Muted", message: "", now: epoch, duration: 1.5, kind: .volume, active: true)
    #expect(state.current?.compact == true && state.current?.active == true)
    let first = state.show(title: "Volume", message: "", now: epoch, duration: 1.5, level: NoticeLevel(kind: .volume, value: 0.5))
    #expect(state.current?.compact == true) // a ring in the wings, the island stays closed
    let key = state.current?.wingKey
    let next = state.show(title: "Volume", message: "", now: epoch, duration: 1.5, level: NoticeLevel(kind: .volume, value: 0.6))
    #expect(first != next && state.current?.wingKey == key) // key presses keep the measured wings
    _ = state.show(title: "Brightness", message: "", now: epoch, duration: 1.5, level: NoticeLevel(kind: .brightness, value: 0.3))
    #expect(state.current?.compact == true && state.current?.wingKey != key)
    var files = NoticeState()
    _ = files.show(title: "Download finished", message: "", now: epoch, duration: 3, kind: .transfer,
                   url: URL(string: "https://example.invalid/file.zip"))
    #expect(files.current?.compact == true && files.current?.url == nil) // only a file is shown in Finder
}
