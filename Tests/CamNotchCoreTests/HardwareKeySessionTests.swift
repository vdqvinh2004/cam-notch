import Testing
@testable import CamNotchCore

@Test func hardwareKeySessionConsumesOnlyHandledSequences() throws {
    let down = try #require(HardwareKey.decode(subtype: 8, data: 0x0a00))
    let up = try #require(HardwareKey.decode(subtype: 8, data: 0x0b00))
    var session = HardwareKeySession()
    var writes = 0
    let unsupported = session.consume(down, modifiersSupported: false) { writes += 1; return .handled }
    let unhandledUp = session.consume(up, modifiersSupported: true) { writes += 1; return .handled }
    let handled = session.consume(down, modifiersSupported: true) { writes += 1; return .handled }
    let handledUp = session.consume(up, modifiersSupported: true) { writes += 1; return .handled }
    #expect(!unsupported && !unhandledUp && handled && handledUp)
    #expect(writes == 1)
    let uncertain = session.consume(down, modifiersSupported: true) { .uncertain }
    #expect(uncertain)
    session.reset()
    let afterReset = session.consume(up, modifiersSupported: true) { .handled }
    #expect(!afterReset)
}
