import Foundation
import Testing
@testable import CamNotch

@Test @MainActor func lowMacBatteryWarnsWithMacOSWithoutRepeatedPollingAlerts() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var deliveries = 0
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"),
                         systemNotifier: { _, _ in deliveries += 1 })
    let now = Date(timeIntervalSince1970: 60_000)
    // Not by a percentage: only when macOS itself warns (about 20 minutes left).
    model.applyBatterySnapshot(BatterySnapshot(percentage: 12), at: now)
    #expect(deliveries == 0)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19, warning: true), at: now)
    #expect(deliveries == 1)
    #expect(model.notices.current?.kind == .battery)
    #expect(model.notices.current?.level?.value == 0.19)
    let id = model.notices.current?.id
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, warning: true), at: now.addingTimeInterval(30))
    model.applyBatterySnapshot(BatterySnapshot(warning: true), at: now.addingTimeInterval(60))
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19, warning: true), at: now.addingTimeInterval(90))
    #expect(deliveries == 1)
    #expect(model.notices.current?.id == id)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 23), at: now.addingTimeInterval(120)) // the warning ended
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19, warning: true), at: now.addingTimeInterval(150))
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, onAC: true, warning: true), at: now.addingTimeInterval(180))
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, warning: true), at: now.addingTimeInterval(210))
    #expect(deliveries == 3)
}

@Test @MainActor func lowBatteryEnablingReevaluatesCurrentLevel() throws {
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
    model.applyBatterySnapshot(BatterySnapshot(percentage: 19, warning: true), at: Date())
    #expect(deliveries == 0)
    model.preferences.batteryAlerts = true
    #expect(deliveries == 1)
    model.preferences.batteryAlerts = false
    model.preferences.batteryAlerts = true
    #expect(deliveries == 2)
    model.applyBatterySnapshot(BatterySnapshot(percentage: 18, charging: true, warning: true), at: Date())
    #expect(deliveries == 2)
}
