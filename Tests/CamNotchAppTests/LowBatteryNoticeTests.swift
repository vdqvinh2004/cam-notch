import Foundation
import Testing
@testable import CamNotch

@Test @MainActor func lowMacBatteryWarnsAtInitial19WithoutRepeatedPollingAlerts() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var deliveries = 0
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"),
                         systemNotifier: { _, _ in deliveries += 1 })
    let now = Date(timeIntervalSince1970: 60_000)
    #expect(model.preferences.lowBatteryThreshold == 20)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19), at: now)
    #expect(deliveries == 1)
    #expect(model.notices.current?.kind == .battery)
    #expect(model.notices.current?.level?.value == 0.19)
    let id = model.notices.current?.id
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18), at: now.addingTimeInterval(30))
    model.applyBatterySnapshot(BatterySnapshot(), at: now.addingTimeInterval(60))
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19), at: now.addingTimeInterval(90))
    #expect(deliveries == 1)
    #expect(model.notices.current?.id == id)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 23), at: now.addingTimeInterval(120))
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19), at: now.addingTimeInterval(150))
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, onAC: true), at: now.addingTimeInterval(180))
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18), at: now.addingTimeInterval(210))
    #expect(deliveries == 3)
}

@Test @MainActor func lowBatteryEnablingAndThresholdChangeReevaluateCurrentLevel() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var deliveries = 0
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"),
                         systemNotifier: { _, _ in deliveries += 1 })
    model.applyBatterySnapshot(BatterySnapshot(percentage: 20), at: Date())
    #expect(deliveries == 0)
    model.preferences.batteryAlerts = false
    model.preferences.lowBatteryThreshold = 15
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19), at: Date())
    model.preferences.batteryAlerts = true
    #expect(deliveries == 0)
    model.preferences.lowBatteryThreshold = 20
    #expect(deliveries == 1)
    model.preferences.batteryAlerts = false
    model.preferences.batteryAlerts = true
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, charging: true), at: Date())
    #expect(deliveries == 2)
}
