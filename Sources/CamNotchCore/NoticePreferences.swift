import Foundation

public struct NoticePreferences: Codable, Equatable, Sendable {
    public enum Style: String, CaseIterable, Codable, Sendable { case white, accent, glow, decibel }
    public enum Speed: String, CaseIterable, Codable, Sendable { case smooth, fast, instant }
    public var powerChanges = true
    public var lowPowerChanges = true
    public var fullyCharged = true
    public var peripheralLowBattery = true
    public var peripheralThreshold = 20
    public var calendarUpcoming = false
    public var calendarEnded = false
    public var calendarLeadMinutes = 15
    public var hourlyChime = false
    public var mediaChanges = false
    public var focusBattery = true
    public var focusConnectivity = true
    public var focusDisplay = true
    public var focusSound = true
    public var focusCalendar = false
    public var focusMedia = false
    public var sounds = false
    public var lockSounds = false
    public var statusDuration: Double = 5
    public var hudDuration: Double = 1.5
    public var calendarDuration: Double = 4
    public var mediaDuration: Double = 3
    public var showPercentage = true
    public var showHUDSymbol = true
    public var showOutputName = true
    public var style: Style = .white
    public var speed: Speed = .smooth
    public init() {}

    public static func decode(_ data: Data?) -> Self {
        guard let data, data.count <= 16_384, var result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        result.peripheralThreshold = min(50, max(5, result.peripheralThreshold))
        result.calendarLeadMinutes = min(120, max(1, result.calendarLeadMinutes))
        result.statusDuration = duration(result.statusDuration, fallback: 5)
        result.hudDuration = duration(result.hudDuration, fallback: 1.5)
        result.calendarDuration = duration(result.calendarDuration, fallback: 4)
        result.mediaDuration = duration(result.mediaDuration, fallback: 3)
        return result
    }
    public func allowsDuringFocus(_ kind: NoticeKind) -> Bool {
        switch kind {
        case .battery, .peripheralBattery, .power, .lowPower: focusBattery
        case .connectivity: focusConnectivity
        case .brightness: focusDisplay
        case .volume, .audioOutput: focusSound
        case .calendar: focusCalendar
        case .media: focusMedia
        case .focus: true
        default: false
        }
    }

    private static func duration(_ value: Double, fallback: Double) -> Double {
        value.isFinite && (0.5...15).contains(value) ? value : fallback
    }
}
