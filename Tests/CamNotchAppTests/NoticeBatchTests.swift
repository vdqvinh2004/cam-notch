import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@Test @MainActor func batchPowerAndPeripheralNoticesUseProductionPolicyWithoutHardware() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var systemDeliveries = 0
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"), systemNotifier: { _, _ in systemDeliveries += 1 })
    let now = Date(timeIntervalSince1970: 90_000)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 80), at: now)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 80, onAC: true, lowPower: true), at: now)
    #expect(model.notices.current?.kind == .power)
    #expect(model.notices.current?.message.contains("Low Power Mode on") == true)
    let device = ConnectedPeripheral(id: "fixture", name: "Headphones", battery: PeripheralBattery(values: ["left": 19, "case": 10]))
    model.handlePeripheralSample([device], at: now)
    #expect(model.notices.current?.kind == .power) // the warning waits its turn
    model.notices.expire(at: now.addingTimeInterval(5))
    #expect(model.notices.current?.kind == .peripheralBattery)
    #expect(systemDeliveries == 1)
    model.handlePeripheralSample([device], at: now.addingTimeInterval(2))
    #expect(systemDeliveries == 1)
    model.setNoticesSuspended(true)
    #expect(model.notices.current == nil)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 10), at: now)
    #expect(systemDeliveries == 1)
    model.setNoticesSuspended(false)
    #expect(model.notices.current == nil)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 10), at: now)
    #expect(model.notices.current?.kind == .battery)
    #expect(systemDeliveries == 2)
    model.stop()
}

@Test @MainActor func batchCalendarOptsAndPreferencePersistenceAreIsolated() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    model.calendarAlertsEnabled = true
    model.noticePreferences.calendarEnded = true
    model.noticePreferences.hudDuration = 2.5
    let now = Date(timeIntervalSince1970: 90_000)
    let event = CalendarMilestones.Event(id: "fixture", start: now.addingTimeInterval(1), end: now.addingTimeInterval(3))
    model.handleCalendarMilestones([event], at: now)
    model.handleCalendarMilestones([event], at: now.addingTimeInterval(1))
    #expect(model.notices.current?.title == "Calendar event starting")
    model.handleCalendarMilestones([], at: now.addingTimeInterval(3))
    #expect(model.notices.current?.title == "Calendar event ended")
    let reopened = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    #expect(reopened.noticePreferences.hudDuration == 2.5)
    #expect(reopened.noticePreferences.calendarEnded)
    #expect(!reopened.focus.requested)
    #expect(reopened.focus.snapshot == nil)
    model.stop(); reopened.stop()
}
