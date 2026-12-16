import Foundation
import Testing
@testable import CamNotchCore

@Test func outputIconPayloadSurvivesConnectionQueue() {
    var notices = NoticeState()
    let now = Date(timeIntervalSince1970: 50_000)
    _ = notices.show(title: "Connected", message: "", now: now, duration: 5, kind: .connectivity)
    let output = AudioOutputNotice(name: "Fixture Mac", appearance: .mac)
    let id = notices.show(title: "Audio output", message: output.name, now: now, duration: 2, audioOutput: output)
    #expect(notices.current?.kind == .connectivity)
    notices.expire(at: now.addingTimeInterval(5))
    #expect(notices.current?.id == id)
    #expect(notices.current?.audioOutput == output)
    #expect(notices.current?.deadline == now.addingTimeInterval(7))
}

@Test func outputIconPayloadRejectsRemoteURLsAndConflictingPayloads() {
    let output = AudioOutputNotice(name: "Fixture", iconURL: URL(string: "https://example.invalid/icon.png"))
    #expect(output.iconURL == nil)
    var notices = NoticeState()
    let rejected = notices.show(title: "Conflict", message: "", now: Date(), duration: 2,
                                 level: NoticeLevel(kind: .volume, value: 0.5), audioOutput: output)
    #expect(rejected == nil)
    #expect(notices.current == nil)
    #expect(AudioOutputAppearance.mac.symbol == "laptopcomputer")
    #expect(AudioOutputAppearance.speaker.symbol == "hifispeaker.fill")
}

@Test func bluetoothOutputIsMatchedToItsDeviceByAddress() {
    // Core Audio's UID for a Bluetooth output starts with the device address, in either case.
    let pods = ConnectedPeripheral(id: "aa-bb-cc-dd-ee-ff", name: "Fixture", appearance: .headphones, appleProductID: 0x2024)
    #expect(pods.carries(outputUID: "AA-BB-CC-DD-EE-FF:output"))
    #expect(!pods.carries(outputUID: "BuiltInSpeakerDevice"))
    #expect(pods.modelSymbol == "airpodspro")
    #expect(ConnectedPeripheral(id: "x", name: "Fixture").modelSymbol == nil)
}
