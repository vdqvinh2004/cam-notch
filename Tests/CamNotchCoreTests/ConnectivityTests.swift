import Foundation
import Testing
import MediaBridge
@testable import CamNotchCore

private let start = Date(timeIntervalSince1970: 20_000)
private let headphones = ConnectedPeripheral(id: "fixture-headphones", name: "Test headphones")

@Test func connectivityBaselineDoesNotAnnounceExistingDevices() {
    var changes = ConnectivityChanges()
    let baseline = changes.observe([headphones], at: start)
    let unchanged = changes.observe([headphones], at: start.addingTimeInterval(2))
    #expect(baseline.isEmpty)
    #expect(unchanged.isEmpty)
}

@Test func connectivityDebouncesReconnectAndCoalescesDuplicates() {
    var changes = ConnectivityChanges()
    _ = changes.observe([headphones], at: start)
    let transient = changes.observe([], at: start.addingTimeInterval(1))
    let recovered = changes.observe([headphones], at: start.addingTimeInterval(1.5))
    let candidate = changes.observe([], at: start.addingTimeInterval(2))
    let disconnected = changes.observe([], at: start.addingTimeInterval(3))
    #expect(transient.isEmpty && recovered.isEmpty && candidate.isEmpty)
    #expect(disconnected.count == 1)
    #expect(disconnected.first?.connected == false)
    let unchanged = changes.observe([], at: start.addingTimeInterval(4))
    let duplicateCandidate = changes.observe([headphones, headphones], at: start.addingTimeInterval(5))
    let connected = changes.observe([headphones], at: start.addingTimeInterval(6))
    #expect(unchanged.isEmpty && duplicateCandidate.isEmpty)
    #expect(connected.count == 1)
    #expect(connected.first?.connected == true)
}

@Test func connectivityWakeGapAndClockRollbackRebaselineWithoutReplay() {
    var changes = ConnectivityChanges()
    _ = changes.observe([headphones], at: start)
    let wake = changes.observe([], at: start.addingTimeInterval(30))
    let unchanged = changes.observe([], at: start.addingTimeInterval(31))
    let rollback = changes.observe([headphones], at: start)
    changes.reset()
    let reset = changes.observe([], at: start.addingTimeInterval(1))
    #expect(wake.isEmpty && unchanged.isEmpty && rollback.isEmpty && reset.isEmpty)
}

@Test func batteryChangesDoNotBecomeConnectionChanges() {
    var changes = ConnectivityChanges()
    _ = changes.observe([headphones], at: start)
    let updated = ConnectedPeripheral(id: headphones.id, name: "Renamed", battery: PeripheralBattery(values: ["left": 80]))
    let renamed = changes.observe([updated], at: start.addingTimeInterval(2))
    let unchanged = changes.observe([updated], at: start.addingTimeInterval(4))
    #expect(renamed.isEmpty && unchanged.isEmpty)
}

@Test func peripheralBatteryRejectsAmbiguousAndOutOfRangeValues() {
    let battery = PeripheralBattery(values: ["single": 0, "left": 255, "right": 100, "case": -1])
    #expect(battery.single == nil)
    #expect(battery.left == nil)
    #expect(battery.right == 100)
    #expect(battery.caseLevel == nil)
    #expect(ConnectedPeripheral(id: "fixture", name: "  ").name == "Bluetooth device")
}

@Test func peripheralAppearanceUsesDeviceClassNotName() {
    #expect(PeripheralAppearance(majorClass: 4, minorClass: 1) == .headphones)
    #expect(PeripheralAppearance(majorClass: 4, minorClass: 2) == .headphones)
    #expect(PeripheralAppearance(majorClass: 4, minorClass: 6) == .headphones)
    #expect(PeripheralAppearance(majorClass: 4, minorClass: 5) == .generic)
    #expect(PeripheralAppearance(majorClass: 5, minorClass: 6) == .generic)
    #expect(PeripheralAppearance(majorClass: 5, minorClass: 0x10) == .keyboard)
    #expect(PeripheralAppearance(majorClass: 5, minorClass: 0x20) == .pointer)
    #expect(PeripheralAppearance(majorClass: 5, minorClass: 0x30) == .keyboard)
    #expect(ConnectedPeripheral(id: "k", name: "Magic Keyboard", appearance: .keyboard).symbol == "keyboard")
    #expect(ConnectedPeripheral(id: "t", name: "Desk pad", appearance: .pointer, appleProductID: 0x0265).symbol == "rectangle.and.hand.point.up.left")
    #expect(ConnectedPeripheral(id: "p", name: "Magic Trackpad", appearance: .pointer).symbol == "computermouse")
    #expect(ConnectedPeripheral(id: "m", name: "MX Master 3S", appearance: .pointer).symbol == "computermouse")
    #expect(ConnectedPeripheral(id: "fixture", name: "AirPods").appearance == .generic)
}

@Test func connectionNoticePayloadKeepsPriorityAndRejectsConflictingLevel() throws {
    let device = ConnectedPeripheral(id: "fixture", name: "Headphones", battery: PeripheralBattery(values: ["left": 70]),
                                     appearance: .headphones)
    let change = ConnectivityChange(device: device, connected: true)
    var state = NoticeState()
    let connectionID = state.show(title: "Connected", message: "", now: start, duration: 5, connection: change)
    #expect(state.current?.kind == .connectivity)
    #expect(state.current?.connection == change)
    let timerID = state.show(title: "Low battery", message: "", now: start, duration: 1, kind: .battery)
    #expect(state.current?.id == connectionID) // the warning waits its turn
    #expect(state.current?.connection?.device.battery.left == 70)
    state.expire(at: start.addingTimeInterval(5))
    #expect(state.current?.id == timerID)
    let invalid = state.show(title: "Conflicting", message: "", now: start, duration: 5,
                             level: NoticeLevel(kind: .volume, value: 0.5), connection: change)
    #expect(invalid == nil)
    #expect(state.current?.id == timerID)
}

private final class BatteryFixture: NSObject {
    @objc func batteryPercentSingle() -> UInt8 { 0 }
    @objc func batteryPercentLeft() -> UInt8 { 85 }
    @objc func batteryPercentRight() -> UInt8 { 255 }
    @objc func batteryPercentCase() -> UInt8 { 50 }
}

private final class WrongBatterySignature: NSObject {
    @objc func batteryPercentLeft() -> String { "85" }
    @objc func batteryPercentCase() -> Int { 50 }
}

@Test func bluetoothBatteryBridgeRequiresExactGetterABI() {
    let battery = CNReadBluetoothBattery(BatteryFixture())
    #expect(battery["left"]?.intValue == 85)
    #expect(battery["case"]?.intValue == 50)
    #expect(battery["single"] == nil)
    #expect(battery["right"] == nil)
    #expect(CNReadBluetoothBattery(NSObject()).isEmpty)
    #expect(CNReadBluetoothBattery(WrongBatterySignature()).isEmpty)
}

@Test func compactPeripheralShowsEmptierEarbudAndAirPodsSymbol() {
    #expect(PeripheralBattery(values: ["left": 80, "right": 40, "case": 10]).lowest == 40)
    #expect(PeripheralBattery(values: ["single": 70, "case": 10]).lowest == 70)
    #expect(PeripheralBattery(values: ["case": 0]).lowest == nil)
    // The model comes from Apple's product ID, not the name: a renamed pair keeps its symbol, a namesake does not borrow it.
    #expect(ConnectedPeripheral(id: "a", name: "Desk buds", appearance: .headphones, appleProductID: 0x2024).symbol == "airpodspro")
    #expect(ConnectedPeripheral(id: "b", name: "Fixture", appearance: .headphones, appleProductID: 0x2013).symbol == "airpods.gen3")
    #expect(ConnectedPeripheral(id: "c", name: "AirPods Max", appearance: .headphones).symbol == "headphones")
    #expect(ConnectedPeripheral(id: "d", name: "Fixture", appearance: .headphones, appleProductID: 0x7FFF).symbol == "headphones")
}

@Test func batteryAndConnectionNoticesTakeTheCompactWings() {
    var notices = NoticeState()
    let change = ConnectivityChange(device: headphones, connected: true)
    _ = notices.show(title: "Bluetooth connected", message: "", now: start, duration: 5, connection: change)
    #expect(notices.current?.compact == true)
    _ = notices.show(title: "Power connected", message: "", now: start, duration: 5, kind: .power, percent: 140)
    #expect(notices.current?.compact == true)
    #expect(notices.current?.percent == nil) // out of range is dropped, never drawn as a full ring
    var calendar = NoticeState()
    _ = calendar.show(title: "Calendar event soon", message: "", now: start, duration: 5, kind: .calendar)
    #expect(calendar.current?.compact == false)
}
