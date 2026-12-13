import Foundation
import Testing
@testable import CamNotchCore

@Test func calendarStartAlertsFireOnceWithoutReplayAfterGaps() {
    let base = Date(timeIntervalSince1970: 10_000)
    let event = CalendarStartAlerts.Event(id: "fixture", start: base.addingTimeInterval(2))
    var alerts = CalendarStartAlerts()
    let initial = alerts.observe([event], now: base)
    let started = alerts.observe([event], now: base.addingTimeInterval(3))
    let duplicate = alerts.observe([event], now: base.addingTimeInterval(4))
    let backwards = alerts.observe([event], now: base)
    let repeated = alerts.observe([event], now: base.addingTimeInterval(3))
    #expect(initial == 0)
    #expect(started == 1)
    #expect(duplicate == 0)
    #expect(backwards == 0)
    #expect(repeated == 0)
    let sleptThrough = CalendarStartAlerts.Event(id: "after-sleep", start: base.addingTimeInterval(99))
    let woke = alerts.observe([sleptThrough], now: base.addingTimeInterval(100))
    #expect(woke == 0)
    alerts.reset()
    let reset = alerts.observe([event], now: base.addingTimeInterval(4))
    #expect(reset == 0)
}

@Test func calendarStartAlertsHandleDuplicatesAndInvalidEvents() {
    let base = Date(timeIntervalSince1970: 10_000)
    let valid = CalendarStartAlerts.Event(id: "fixture", start: base.addingTimeInterval(1))
    let invalid = CalendarStartAlerts.Event(id: "", start: base.addingTimeInterval(1))
    var alerts = CalendarStartAlerts()
    let initial = alerts.observe([valid], now: base)
    let started = alerts.observe([valid, valid, invalid], now: base.addingTimeInterval(1))
    #expect(initial == 0)
    #expect(started == 1)
}
