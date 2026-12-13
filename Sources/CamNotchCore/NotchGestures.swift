import Foundation

public enum LiveEvent {
    /// An event is worth a live activity from its lead time until it ends; all-day events never are.
    public static func isLive(start: Date, end: Date, allDay: Bool, now: Date, leadMinutes: Int) -> Bool {
        guard !allDay, end > start else { return false }
        return now >= start.addingTimeInterval(-Double(max(0, leadMinutes)) * 60) && now < end
    }
}

/// Direction the fingers moved, independent of the natural-scrolling setting.
public enum SwipeDirection: Equatable, Sendable { case up, down, left, right }

/// Turns one trackpad scroll gesture into at most one swipe. Momentum and wheel events never count.
public struct SwipeRecognizer: Sendable {
    public static let threshold = 36.0
    private var dx = 0.0
    private var dy = 0.0
    private var tracking = false
    private var fired = false

    public init() {}

    public mutating func feed(began: Bool, ended: Bool, momentum: Bool,
                              deltaX: Double, deltaY: Double, invertedFromDevice: Bool) -> SwipeDirection? {
        guard !momentum else { return nil }
        if began { dx = 0; dy = 0; fired = false; tracking = true }
        guard tracking else { return nil }
        if ended { tracking = false; return nil }
        guard !fired, deltaX.isFinite, deltaY.isFinite else { return nil }
        // Natural scrolling reports content movement, which already follows the fingers.
        let sign = invertedFromDevice ? 1.0 : -1.0
        dx += deltaX * sign
        dy += deltaY * sign
        guard max(abs(dx), abs(dy)) >= Self.threshold else { return nil }
        // A diagonal stroke is ambiguous: wait until one axis clearly dominates.
        if abs(dx) >= abs(dy) * 1.5 { fired = true; return dx > 0 ? .right : .left }
        if abs(dy) >= abs(dx) * 1.5 { fired = true; return dy > 0 ? .down : .up }
        return nil
    }
}
