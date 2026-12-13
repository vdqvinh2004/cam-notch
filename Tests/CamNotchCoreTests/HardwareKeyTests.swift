import Testing
@testable import CamNotchCore

@Test func hardwareKeysDecodeOnlyKnownAuxiliaryPayloads() {
    let down = HardwareKey.decode(subtype: 8, data: 0x0a00)
    #expect(down?.action == .volumeUp)
    #expect(down?.phase == .down)
    #expect(down?.repeating == false)
    let repeatDown = HardwareKey.decode(subtype: 8, data: (3 << 16) | 0x0a01)
    #expect(repeatDown?.action == .brightnessDown)
    #expect(repeatDown?.repeating == true)
    #expect(HardwareKey.decode(subtype: 8, data: (7 << 16) | 0x0b00)?.phase == .up)
    #expect(HardwareKey.decode(subtype: 7, data: 0x0a00) == nil)
    #expect(HardwareKey.decode(subtype: 8, data: (99 << 16) | 0x0a00) == nil)
    #expect(HardwareKey.decode(subtype: 8, data: 0x0c00) == nil)
    #expect(HardwareKey.decode(subtype: 8, data: 0x0a02) == nil)
    #expect(HardwareKey.decode(subtype: 8, data: -1) == nil)
}
