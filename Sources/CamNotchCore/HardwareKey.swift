import Foundation

/// The auxiliary-control payload is decoded without retaining unrelated keyboard input.
public struct HardwareKey: Equatable, Sendable {
    public enum Action: Hashable, Sendable { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown }
    public enum Phase: Equatable, Sendable { case down, up }
    public let action: Action
    public let phase: Phase
    public let repeating: Bool

    public static func decode(subtype: Int, data: Int) -> HardwareKey? {
        guard subtype == 8, data >= 0, data <= Int(UInt32.max) else { return nil }
        let payload = UInt32(data)
        let action: Action
        switch payload >> 16 {
        case 0: action = .volumeUp
        case 1: action = .volumeDown
        case 2: action = .brightnessUp
        case 3: action = .brightnessDown
        case 7: action = .mute
        default: return nil
        }
        let phase: Phase
        switch (payload >> 8) & 0xff {
        case 0x0a: phase = .down
        case 0x0b: phase = .up
        default: return nil
        }
        guard payload & 0xfe == 0 else { return nil }
        return HardwareKey(action: action, phase: phase, repeating: payload & 1 != 0)
    }
}
