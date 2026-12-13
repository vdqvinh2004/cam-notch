import Foundation

/// What CamNotch shows on the lock screen. Everything is off until the person turns widgets on: anyone at the Mac can
/// read the lock screen.
public struct LockScreenPreferences: Codable, Equatable, Sendable {
    public enum MediaStyle: String, CaseIterable, Codable, Sendable { case glass, clear }
    public static let offsetRange = -200...200
    public static let idleRange = 1...60
    public static let keepAwakeRange = 1...120

    public var widgets = false
    public var nowPlaying = true
    public var battery = true
    public var connectivity = false
    public var focus = false
    public var calendar = false
    public var weather = false
    public var mediaStyle: MediaStyle = .glass
    /// Minutes a paused player stays on the lock screen.
    public var idleMinutes = 10
    public var volumeControl = false
    /// Points the widgets move down (negative: up) from their default place below the clock.
    public var offset = 0
    /// Keeps the display on for `keepAwakeMinutes` after the Mac locks.
    public var keepAwake = false
    public var keepAwakeMinutes = 10

    public init() {}

    /// Settings saved by an earlier version lack newer keys, and stored numbers are clamped: keep what is valid.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self()
        func value<T: Decodable>(_ key: CodingKeys, _ defaultValue: T) -> T {
            ((try? values.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? defaultValue
        }
        widgets = value(.widgets, fallback.widgets)
        nowPlaying = value(.nowPlaying, fallback.nowPlaying)
        battery = value(.battery, fallback.battery)
        connectivity = value(.connectivity, fallback.connectivity)
        focus = value(.focus, fallback.focus)
        calendar = value(.calendar, fallback.calendar)
        weather = value(.weather, fallback.weather)
        mediaStyle = value(.mediaStyle, fallback.mediaStyle)
        idleMinutes = value(.idleMinutes, fallback.idleMinutes).clamped(to: Self.idleRange)
        volumeControl = value(.volumeControl, fallback.volumeControl)
        offset = value(.offset, fallback.offset).clamped(to: Self.offsetRange)
        keepAwake = value(.keepAwake, fallback.keepAwake)
        keepAwakeMinutes = value(.keepAwakeMinutes, fallback.keepAwakeMinutes).clamped(to: Self.keepAwakeRange)
    }

    public static func decode(_ data: Data?) -> Self {
        guard let data, data.count <= 4_096, let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    /// The player shows while it plays, and for `idleMinutes` after it paused.
    public func showsMedia(hasTrack: Bool, playing: Bool, pausedSince: Date?, now: Date) -> Bool {
        guard widgets, nowPlaying, hasTrack else { return false }
        if playing { return true }
        guard let pausedSince else { return false }
        return now.timeIntervalSince(pausedSince) < Double(idleMinutes * 60)
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int { Swift.min(range.upperBound, Swift.max(range.lowerBound, self)) }
}
