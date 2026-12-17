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

@Test func calendarMilestonesStopAtDeliveredCapacity() {
    var gate = CalendarMilestones()
    let base = Date(timeIntervalSince1970: 10_000)
    _ = gate.observe([], at: base, leadMinutes: 0)
    var total = 0
    for tick in 1...8 {
        let now = base.addingTimeInterval(Double(tick))
        let events = (0..<100).map { CalendarMilestones.Event(id: "e\(tick)-\($0)", start: now.addingTimeInterval(-0.5), end: now) }
        total += gate.observe(events, at: now, leadMinutes: 0).reduce(0) { $0 + $1.count }
    }
    #expect(total == 2048) // 8 ticks × 300 fresh deadlines, but delivered keys stop at the bound
}
