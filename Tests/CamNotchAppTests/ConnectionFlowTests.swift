import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@Test @MainActor func connectionAndReturnToMacPreserveOutputIntervalWithoutVolumeGesture() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    defer { model.stop() }
    let time = Date(timeIntervalSince1970: 100_000)
    let device = ConnectedPeripheral(id: "fixture-headphones", name: "Fixture headphones", appearance: .headphones)
    let speakers = AudioState(output: AudioOutput(id: 1, uid: "fixture-mac", name: "Fixture Mac", appearance: .mac), volume: 0.4, muted: false)
    let headphones = AudioState(output: AudioOutput(id: 2, uid: "fixture-headphones", name: "Fixture headphones", appearance: .headphones), volume: 0.7, muted: false)
    model.handleAudioChange(previous: AudioState(), current: speakers, at: time)
    #expect(model.notices.current == nil)
    model.handleConnectivityChanges([ConnectivityChange(device: device, connected: true)], at: time)
    model.handleAudioChange(previous: speakers, current: headphones, at: time.addingTimeInterval(0.1))
    #expect(model.notices.current?.connection?.connected == true)
    // The output is the device just connected: its wings said so, and no output notice follows.
    model.notices.expire(at: time.addingTimeInterval(5.1))
    #expect(model.notices.current == nil)
    model.handleConnectivityChanges([ConnectivityChange(device: device, connected: false)], at: time.addingTimeInterval(10))
    model.handleAudioChange(previous: headphones, current: AudioState(), at: time.addingTimeInterval(10.1))
    model.handleAudioChange(previous: AudioState(), current: speakers, at: time.addingTimeInterval(10.2))
    #expect(model.notices.current?.connection?.connected == false)
    model.notices.expire(at: time.addingTimeInterval(15.1))
    #expect(model.notices.current?.audioOutput?.appearance == .mac)
    #expect(model.notices.current?.audioOutput?.name == "Fixture Mac")
    model.setNoticesSuspended(true)
    model.setNoticesSuspended(false)
    model.notices.expire(at: time.addingTimeInterval(16))
    #expect(model.notices.current == nil)
    model.handleConnectivityChanges([], at: time.addingTimeInterval(17))
    #expect(model.notices.current == nil)
    #expect(!model.connectivity.requested)
    #expect(!model.focus.requested)
}

@Test @MainActor func disconnectedLowBatteryDeviceRetractsWarningEvenWhileAnotherDeviceRemains() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var deliveries = 0
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"), systemNotifier: { _, _ in deliveries += 1 })
    defer { model.stop() }
    let time = Date(timeIntervalSince1970: 100_000)
    let low = ConnectedPeripheral(id: "low", name: "Fixture low", battery: PeripheralBattery(values: ["left": 19]))
    let other = ConnectedPeripheral(id: "other", name: "Fixture other", battery: PeripheralBattery(values: ["single": 70]))
    model.handlePeripheralSample([low, other], at: time)
    #expect(model.notices.current?.kind == .peripheralBattery)
    #expect(deliveries == 1)
    model.handlePeripheralSample([low, other], at: time.addingTimeInterval(1))
    #expect(deliveries == 1)
    model.handlePeripheralSample([other], at: time.addingTimeInterval(2))
    #expect(model.notices.current?.kind != .peripheralBattery)
    model.notices.expire(at: time.addingTimeInterval(3))
    #expect(model.notices.current?.kind != .peripheralBattery)
    #expect(deliveries == 1)
}

@Test @MainActor func disconnectedPeripheralWarningCannotResumeFromUrgentQueue() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    defer { model.stop() }
    let time = Date(timeIntervalSince1970: 100_000)
    let low = ConnectedPeripheral(id: "low", name: "Fixture low", battery: PeripheralBattery(values: ["case": 10]))
    let other = ConnectedPeripheral(id: "other", name: "Fixture other")
    model.handlePeripheralSample([low, other], at: time)
    _ = model.notices.show(title: "Battery fixture", message: "", now: time, duration: 3, kind: .battery)
    #expect(model.notices.current?.kind == .peripheralBattery)
    model.handlePeripheralSample([other], at: time.addingTimeInterval(1))
    model.notices.expire(at: time.addingTimeInterval(1))
    #expect(model.notices.current?.kind == .battery)
    model.notices.expire(at: time.addingTimeInterval(4))
    #expect(model.notices.current == nil) // the retired warning never comes back
}

@Test @MainActor func outputNoticeCarriesTheNewOutputsOwnVolume() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    defer { model.stop() }
    let time = Date(timeIntervalSince1970: 200_000)
    let speakers = AudioState(output: AudioOutput(id: 1, uid: "fixture-mac", name: "Fixture Mac", appearance: .mac), volume: 0.4, muted: false)
    let pods = AudioState(output: AudioOutput(id: 2, uid: "fixture-pods", name: "Fixture pods", appearance: .headphones), volume: 0.7, muted: true)
    model.handleAudioChange(previous: AudioState(), current: speakers, at: time)
    model.handleAudioChange(previous: speakers, current: pods, at: time.addingTimeInterval(1))
    #expect(model.notices.current?.audioOutput?.name == "Fixture pods")
    #expect(model.notices.current?.audioOutput?.uid == "fixture-pods")
    #expect(model.notices.current?.percent == 70) // the pods' level, not the speakers' 40
    #expect(model.notices.current?.active == true)
    model.handleAudioChange(previous: pods, current: speakers, at: time.addingTimeInterval(5))
    #expect(model.notices.current?.audioOutput?.name == "Fixture Mac")
    #expect(model.notices.current?.percent == 40)
}
