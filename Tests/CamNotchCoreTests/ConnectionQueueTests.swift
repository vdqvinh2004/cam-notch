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
