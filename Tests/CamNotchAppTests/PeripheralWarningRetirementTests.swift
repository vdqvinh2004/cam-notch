import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@Test @MainActor func unrelatedDisconnectPreservesWarningAndPreferenceChangesRetireIt() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    defer { model.stop() }
    let time = Date(timeIntervalSince1970: 100_000)
    let low = ConnectedPeripheral(id: "low", name: "Fixture low", battery: PeripheralBattery(values: ["left": 19]))
    let other = ConnectedPeripheral(id: "other", name: "Fixture other")
    model.handlePeripheralSample([low, other], at: time)
    let initial = try #require(model.notices.current)
    model.handlePeripheralSample([low], at: time.addingTimeInterval(1))
    #expect(model.notices.current?.id == initial.id)
    model.noticePreferences.peripheralThreshold = 15
    #expect(model.notices.current == nil)
    model.handlePeripheralSample([low], at: time.addingTimeInterval(2))
    #expect(model.notices.current == nil)
    model.noticePreferences.peripheralThreshold = 20
    model.handlePeripheralSample([low], at: time.addingTimeInterval(3))
    #expect(model.notices.current?.kind == .peripheralBattery)
    model.noticePreferences.peripheralLowBattery = false
    #expect(model.notices.current == nil)
    model.notices.expire(at: time.addingTimeInterval(4))
    #expect(model.notices.current == nil)
}
