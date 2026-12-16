import Foundation
import Testing
@testable import CamNotchCore

private let origin = Date(timeIntervalSince1970: 10_000)

@Test func urgentNoticeSurvivesContinuousHardwareNotices() throws {
    var state = NoticeState()
    let timer = state.show(title: "Low battery", message: "", now: origin, duration: 8, kind: .battery)
    for index in 0..<100 {
        let time = origin.addingTimeInterval(Double(index) / 20)
        _ = state.show(title: "Volume", message: "", now: time, duration: 1.5,
                       level: NoticeLevel(kind: .volume, value: Double(index) / 100))
        #expect(state.current?.id == timer)
    }
    state.expire(at: origin.addingTimeInterval(8))
    #expect(state.current == nil) // Hardware burst is already stale; never replay it.
}

@Test func urgentNoticeWaitsForTheShowingOneThenGetsItsWholeInterval() throws {
    var state = NoticeState()
    let event = state.show(title: "Event", message: "", now: origin, duration: 10, kind: .calendar)
    let battery = state.show(title: "Low battery", message: "", now: origin.addingTimeInterval(1), duration: 2, kind: .battery)
    state.expire(at: origin.addingTimeInterval(3))
    #expect(state.current?.id == event)
    state.expire(at: origin.addingTimeInterval(10))
    #expect(state.current?.id == battery)
    #expect(state.current?.deadline == origin.addingTimeInterval(12))
    state.expire(at: origin.addingTimeInterval(12))
    #expect(state.current == nil)
}

@Test func levelsDuringAWarningAreDroppedAndStaleDismissCannotRemoveLatest() throws {
    var state = NoticeState()
    let timer = state.show(title: "Low battery", message: "", now: origin, duration: 2, kind: .battery)
    let hidden = state.show(title: "Volume", message: "", now: origin, duration: 5, level: NoticeLevel(kind: .volume, value: 0.2))
    #expect(hidden == nil)
    #expect(state.current?.id == timer)
    state.expire(at: origin.addingTimeInterval(2))
    #expect(state.current == nil)
    let old = state.show(title: "Volume", message: "", now: origin.addingTimeInterval(3), duration: 5,
                         level: NoticeLevel(kind: .volume, value: 0.2))
    let latest = state.show(title: "Volume", message: "", now: origin.addingTimeInterval(3.5), duration: 5,
                            level: NoticeLevel(kind: .volume, value: 0.7))
    state.dismiss(id: try #require(old), at: origin.addingTimeInterval(3.5))
    #expect(state.current?.id == latest)
    #expect(state.current?.level?.value == 0.7)
    state.expire(at: origin.addingTimeInterval(8.5))
    #expect(state.current == nil)
}

@Test func queueOrdersByPriorityThenArrivalIndependentOfTitle() throws {
    var state = NoticeState()
    _ = state.show(title: "Same title", message: "", now: origin, duration: 10, kind: .calendar)
    _ = state.show(title: "Same title", message: "", now: origin, duration: 1, kind: .general)
    _ = state.show(title: "Same title", message: "", now: origin, duration: 5, kind: .battery)
    _ = state.show(title: "Same title", message: "", now: origin, duration: 2, kind: .peripheralBattery)
    #expect(state.current?.kind == .calendar)
    state.expire(at: origin.addingTimeInterval(10))
    #expect(state.current?.kind == .battery)
    state.expire(at: origin.addingTimeInterval(15))
    #expect(state.current?.kind == .peripheralBattery)
    state.expire(at: origin.addingTimeInterval(17))
    #expect(state.current?.kind == .general)
    state.expire(at: origin.addingTimeInterval(18))
    // One HUD replaces another; the replaced level is never replayed.
    _ = state.show(title: "Volume", message: "", now: origin.addingTimeInterval(20), duration: 5, kind: .volume)
    _ = state.show(title: "Brightness", message: "", now: origin.addingTimeInterval(20), duration: 2, kind: .brightness)
    #expect(state.current?.kind == .brightness)
    state.expire(at: origin.addingTimeInterval(22))
    #expect(state.current == nil)
}

@Test func dismissPromotesButNeverRevivesExpiredNotices() throws {
    var state = NoticeState()
    _ = state.show(title: "Expired", message: "", now: origin, duration: 1, kind: .calendar)
    let timer = state.show(title: "Low battery", message: "", now: origin, duration: 10, kind: .battery)
    state.dismiss(id: try #require(timer), at: origin.addingTimeInterval(2))
    state.expire(at: origin.addingTimeInterval(2))
    #expect(state.current == nil)
    // A queued notice that waited a minute is old news.
    _ = state.show(title: "Event", message: "", now: origin.addingTimeInterval(100), duration: 50, kind: .calendar)
    _ = state.show(title: "Track", message: "", now: origin.addingTimeInterval(100), duration: 3, kind: .media)
    state.expire(at: origin.addingTimeInterval(160))
    #expect(state.current == nil)
    let invalid = state.show(title: "Invalid", message: "", now: origin, duration: 61)
    #expect(invalid == nil)
    #expect(state.current == nil)
}

@Test func expiryIsReportedOnlyWhenSomethingWouldChange() throws {
    var state = NoticeState()
    #expect(!state.expires(at: origin))
    _ = state.show(title: "Event", message: "", now: origin, duration: 10, kind: .calendar)
    _ = state.show(title: "Low battery", message: "", now: origin.addingTimeInterval(1), duration: 2, kind: .battery)
    #expect(!state.expires(at: origin.addingTimeInterval(3))) // the battery notice waits behind the event
    #expect(state.expires(at: origin.addingTimeInterval(10)))
    state.expire(at: origin.addingTimeInterval(10))
    #expect(state.current?.kind == .battery)
    #expect(!state.expires(at: origin.addingTimeInterval(11)))
    #expect(state.expires(at: origin.addingTimeInterval(12)))
}
