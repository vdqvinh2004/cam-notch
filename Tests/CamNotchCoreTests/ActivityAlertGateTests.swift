import Foundation
import Testing
@testable import CamNotchCore

private let base = Date(timeIntervalSince1970: 70_000)

@Test func powerTransitionsHaveSilentBaselineAndDeduplicateFullCharge() {
    var gate = PowerAlertGate()
    let baseline = gate.observe(onAC: false, lowPower: false, percentage: 19)
    #expect(baseline.isEmpty)
    let changes = gate.observe(onAC: true, lowPower: true, percentage: 19)
    #expect(changes == [.connected, .lowPowerOn])
    let unchanged = gate.observe(onAC: true, lowPower: true, percentage: 19)
    #expect(unchanged.isEmpty)
    let full = gate.observe(onAC: true, lowPower: true, percentage: 100)
    #expect(full == [.fullyCharged])
    let repeated = gate.observe(onAC: true, lowPower: true, percentage: 100)
    #expect(repeated.isEmpty)
    let unplugged = gate.observe(onAC: false, lowPower: false, percentage: 100)
    #expect(unplugged == [.disconnected, .lowPowerOff])
    let unknown = gate.observe(onAC: true, lowPower: true, percentage: nil)
    #expect(unknown.isEmpty)
}

@Test func peripheralWarningsArePerChannelAndSurviveCacheGapsAndReconnects() {
    var gate = PeripheralLowAlerts()
    func device(_ battery: [String: Int]) -> ConnectedPeripheral {
        ConnectedPeripheral(id: "fixture", name: "Headphones", battery: PeripheralBattery(values: battery))
    }
    let first = gate.observe([device(["left": 19, "right": 20, "case": 10])], threshold: 20)
    #expect(first.map(\.channel) == [.left, .caseBattery])
    let cached = gate.observe([device(["left": 19, "case": 10])], threshold: 20)
    #expect(cached.isEmpty)
    _ = gate.observe([], threshold: 20)
    _ = gate.observe([device([:])], threshold: 20)
    let reconnected = gate.observe([device(["left": 19, "case": 10])], threshold: 20)
    #expect(reconnected.isEmpty)
    _ = gate.observe([device(["left": 23])], threshold: 20)
    let recovered = gate.observe([device(["left": 18, "right": 19])], threshold: 20)
    #expect(recovered.map(\.channel) == [.left, .right])
}

@Test func peripheralUnknownAndZeroNeverWarnAndThresholdEditReevaluates() {
    var gate = PeripheralLowAlerts()
    let unknown = ConnectedPeripheral(id: "fixture", name: "Device", battery: PeripheralBattery(values: ["single": 0, "case": 255]))
    let missing = gate.observe([unknown], threshold: 20)
    #expect(missing.isEmpty)
    let known = ConnectedPeripheral(id: "fixture", name: "Device", battery: PeripheralBattery(values: ["single": 19]))
    let belowOld = gate.observe([known], threshold: 15)
    #expect(belowOld.isEmpty)
    let newThreshold = gate.observe([known], threshold: 20)
    #expect(newThreshold.first?.percentage == 19)
}

@Test func calendarMilestonesCoverUpcomingStartingEndedAndNoDuplicates() {
    var gate = CalendarMilestones()
    let event = CalendarMilestones.Event(id: "fixture", start: base.addingTimeInterval(61), end: base.addingTimeInterval(63))
    let baseline = gate.observe([event], at: base, leadMinutes: 1)
    let upcoming = gate.observe([event], at: base.addingTimeInterval(1), leadMinutes: 1)
    #expect(baseline.isEmpty)
    #expect(upcoming.first?.stage == .upcoming)
    // Keep samples close to avoid replay across an actual wake gap.
    for second in 2...60 { _ = gate.observe([event], at: base.addingTimeInterval(Double(second)), leadMinutes: 1) }
    let starting = gate.observe([event], at: base.addingTimeInterval(61), leadMinutes: 1)
    let duplicate = gate.observe([event], at: base.addingTimeInterval(61.5), leadMinutes: 1)
    let ended = gate.observe([], at: base.addingTimeInterval(63), leadMinutes: 1)
    #expect(starting.first?.stage == .starting)
    #expect(duplicate.isEmpty)
    #expect(ended.first?.stage == .ended) // Provider may already have removed just-ended entry.
}

@Test func calendarCancellationAndWakeNeverReplay() {
    var gate = CalendarMilestones()
    let event = CalendarMilestones.Event(id: "fixture", start: base.addingTimeInterval(1), end: base.addingTimeInterval(3))
    _ = gate.observe([event], at: base, leadMinutes: 15)
    _ = gate.observe([], at: base.addingTimeInterval(0.5), leadMinutes: 15)
    let canceled = gate.observe([], at: base.addingTimeInterval(3), leadMinutes: 15)
    #expect(canceled.isEmpty)
    gate.reset()
    _ = gate.observe([event], at: base, leadMinutes: 15)
    let wake = gate.observe([event], at: base.addingTimeInterval(60), leadMinutes: 15)
    #expect(wake.isEmpty)
}

@Test func hourlyChimeCrossingIsOnceAndNoWakeReplay() {
    var gate = HourlyAlertGate()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let boundary = Date(timeIntervalSince1970: 72_000)
    let initial = gate.observe(at: boundary.addingTimeInterval(-1), calendar: calendar)
    let hour = gate.observe(at: boundary, calendar: calendar)
    let repeatSample = gate.observe(at: boundary.addingTimeInterval(1), calendar: calendar)
    let wake = gate.observe(at: boundary.addingTimeInterval(3_600), calendar: calendar)
    #expect(!initial && hour && !repeatSample && !wake)
}

@Test func suppressedAndFocusRestrictedNoticesNeverReplay() {
    var notices = NoticeState()
    _ = notices.show(title: "Track", message: "Private", now: base, duration: 10, kind: .media)
    notices.setSuppressed(true)
    #expect(notices.current == nil)
    let hidden = notices.show(title: "Low battery", message: "", now: base, duration: 8, kind: .battery)
    #expect(hidden == nil)
    notices.setSuppressed(false)
    notices.expire(at: base)
    #expect(notices.current == nil)
    notices.setFocusRestricted(true)
    let denied = notices.show(title: "Track", message: "Private", now: base, duration: 10, kind: .media)
    let allowed = notices.show(title: "Volume", message: "", now: base, duration: 2, kind: .volume)
    #expect(denied == nil && allowed != nil)
}

@Test func noticePreferencesRoundTripAndValidate() throws {
    var preferences = NoticePreferences()
    preferences.powerNotices = false
    preferences.calendarLeadMinutes = -2
    let decoded = NoticePreferences.decode(try JSONEncoder().encode(preferences))
    #expect(!decoded.powerNotices)
    #expect(decoded.calendarLeadMinutes == 1)
    #expect(NoticePreferences.decode(Data("corrupt".utf8)) == NoticePreferences())
    // Settings saved before the presentation options were removed keep what is still offered.
    let older = NoticePreferences.decode(Data(#"{"hudDuration":3,"style":"glow","hourlyChime":true}"#.utf8))
    #expect(older.hourlyChime && older.powerNotices)
    var notices = NoticeState()
    notices.configure(older)
    _ = notices.show(title: "Volume", message: "", now: base, duration: 1.5, kind: .volume)
    #expect(notices.current?.deadline == base.addingTimeInterval(1.5)) // the fixed HUD time
}
