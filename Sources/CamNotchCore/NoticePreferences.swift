import Foundation

/// The notices the owner can turn on or off. How notices look and how long they show is fixed, as on the Dynamic Island.
public struct NoticePreferences: Codable, Equatable, Sendable {
    /// Power connected or disconnected, Low Power Mode, battery fully charged and low accessory batteries.
    public var powerNotices = true
    public var calendarUpcoming = false
    public var calendarLeadMinutes = 15
    public var hourlyChime = false
    public var mediaChanges = false
    public var lockSounds = false
    /// Accessories warn below this level, as the Mac's own low-battery notice does by default.
    public static let peripheralThreshold = 20
    public init() {}

    /// Settings saved by an earlier version lack newer keys, or carry ones no longer offered: keep what is valid.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self()
        func value<T: Decodable>(_ key: CodingKeys, _ defaultValue: T) -> T {
            ((try? values.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? defaultValue
        }
        powerNotices = value(.powerNotices, fallback.powerNotices)
        calendarUpcoming = value(.calendarUpcoming, fallback.calendarUpcoming)
        calendarLeadMinutes = min(120, max(1, value(.calendarLeadMinutes, fallback.calendarLeadMinutes)))
        hourlyChime = value(.hourlyChime, fallback.hourlyChime)
        mediaChanges = value(.mediaChanges, fallback.mediaChanges)
        lockSounds = value(.lockSounds, fallback.lockSounds)
    }

    public static func decode(_ data: Data?) -> Self {
        guard let data, data.count <= 16_384, let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }

    /// While Focus is on (or unknown) only what answers the owner's own action or needs attention shows: batteries and
    /// power, connections, volume, brightness and audio output, and Focus itself. Calendar and track notices wait.
    public func allowsDuringFocus(_ kind: NoticeKind) -> Bool {
        switch kind {
        case .battery, .peripheralBattery, .power, .lowPower, .connectivity, .brightness, .volume, .audioOutput, .focus: true
        default: false
        }
    }
}
