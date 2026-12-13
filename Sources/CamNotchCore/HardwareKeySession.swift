public struct HardwareKeySession: Sendable {
    public enum Outcome: Sendable { case passThrough, handled, uncertain }
    private var held: Set<HardwareKey.Action> = []
    public init() {}
    public mutating func reset() { held.removeAll() }

    /// An uncertain write must not be replayed: it may already have changed hardware.
    public mutating func consume(_ key: HardwareKey, modifiersSupported: Bool,
                                 perform: () -> Outcome) -> Bool {
        if key.phase == .up { return held.remove(key.action) != nil }
        if key.repeating && key.action == .mute { return held.contains(key.action) }
        guard modifiersSupported else { return held.contains(key.action) }
        switch perform() {
        case .passThrough: return held.contains(key.action)
        case .handled, .uncertain:
            held.insert(key.action)
            return true
        }
    }
}
