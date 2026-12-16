import Foundation
import CoreGraphics

public enum ActivityTab: String, CaseIterable, Identifiable, Codable, Sendable {
    /// `live`: a call, microphone or camera use, a screen recording or a transfer, which have no page of their own.
    case media, calendar, files, live, weather
    public var id: String { rawValue }
}

public struct NoticeLevel: Equatable, Sendable {
    public enum Kind: Hashable, Sendable { case volume, brightness, battery }
    public let kind: Kind
    public let value: Double
    public let muted: Bool
    public let previousValue: Double?
    public let decibels: Double?
    public var displayValue: Double { muted ? 0 : value }
    public var initialValue: Double { previousValue ?? displayValue }

    public init?(kind: Kind, value: Double, muted: Bool = false, previousValue: Double? = nil, decibels: Double? = nil) {
        guard value.isFinite, (0...1).contains(value) else { return nil }
        if let previousValue { guard previousValue.isFinite, (0...1).contains(previousValue) else { return nil } }
        self.kind = kind
        self.value = value
        self.muted = kind == .volume && muted
        self.previousValue = previousValue
        self.decibels = kind == .volume ? decibels.flatMap { $0.isFinite && (-200...100).contains($0) ? $0 : nil } : nil
    }
}

public enum NoticeKind: Sendable {
    case general, volume, brightness, audioOutput, connectivity, calendar, battery
    case power, lowPower, peripheralBattery, media, hourly, focus, transfer

    /// A level shown in answer to a key or a slider, not an announcement.
    fileprivate var isHUD: Bool { self == .volume || self == .brightness }
    fileprivate static let urgent = 3
    fileprivate var priority: Int {
        switch self {
        case .battery, .peripheralBattery: 3
        case .calendar: 2
        case .connectivity: 1
        default: 0
        }
    }
}

public struct Notice: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let message: String
    public let deadline: Date
    public let kind: NoticeKind
    public let level: NoticeLevel?
    public let connection: ConnectivityChange?
    public let audioOutput: AudioOutputNotice?
    /// A battery level the compact wings show as a ring and a number.
    public let percent: Int?
    /// The state the notice announces, as it was then: power connected, Low Power Mode or Focus on, sound muted.
    public let active: Bool?
    /// The accessory a low-battery notice is about.
    public let device: ConnectedPeripheral?
    /// The finished file, shown in Finder when the notice is clicked.
    public let url: URL?

    /// What the notice is about: a newer notice about the same thing replaces it rather than queueing.
    fileprivate var subject: String { "\(kind)|\(connection?.device.id ?? url?.path ?? "")" }

    /// Shown in the closed island's wings (a mark, then a ring or a word), like a Live Activity in its compact
    /// presentation, rather than as a row below the island.
    public var compact: Bool {
        switch kind {
        case .connectivity: connection != nil
        case .volume: level == nil // a mute toggle with no level to draw
        case .power, .lowPower, .peripheralBattery, .focus, .battery, .audioOutput, .hourly, .transfer: true
        default: false
        }
    }
}

/// The island shows one notice at a time. Announcements wait their turn in a queue, urgent ones first, and each gets its
/// whole display interval when it comes up; a newer state of the same thing (the same kind about the same device) takes
/// the older one's place instead of queueing behind it. Level HUDs answer a gesture, so they show at once: the notice they
/// interrupt resumes afterwards with the time it had left, and a HUD is never queued, since a stale level means nothing.
public struct NoticeState: Sendable {
    public private(set) var current: Notice?
    private var suppressed = false
    private var preferences: NoticePreferences?
    private var focusRestricted = false
    public mutating func configure(_ preferences: NoticePreferences) {
        self.preferences = preferences
        filterForFocus()
    }
    public mutating func setFocusRestricted(_ value: Bool) {
        focusRestricted = value
        filterForFocus()
    }
    private mutating func filterForFocus() {
        guard focusRestricted else { return }
        let settings = preferences ?? NoticePreferences()
        queue.removeAll { !settings.allowsDuringFocus($0.notice.kind) }
        if let current, !settings.allowsDuringFocus(current.kind) { self.current = nil }
    }
    public func canPresent(_ kind: NoticeKind) -> Bool {
        !suppressed && (!focusRestricted || (preferences ?? NoticePreferences()).allowsDuringFocus(kind))
    }
    public mutating func setSuppressed(_ value: Bool) {
        suppressed = value
        if value { clear() }
    }
    public mutating func clear() { current = nil; queue.removeAll() }
    public mutating func dismiss(kind: NoticeKind) {
        queue.removeAll { $0.notice.kind == kind }
        if current?.kind == kind { current = nil }
    }
    private struct Queued: Sendable {
        var notice: Notice
        /// How long it shows once it comes up: its whole interval, or what was left when a HUD interrupted it.
        var duration: TimeInterval
        /// An announcement that waited this long is old news and is dropped.
        var staleAt: Date
    }
    private var queue: [Queued] = []
    private static let maximumWait: TimeInterval = 60
    public init() {}

    @discardableResult
    public mutating func show(title: String, message: String, now: Date, duration: TimeInterval,
                              level: NoticeLevel? = nil, kind: NoticeKind = .general,
                              connection: ConnectivityChange? = nil, audioOutput: AudioOutputNotice? = nil,
                              percent: Int? = nil, active: Bool? = nil, device: ConnectedPeripheral? = nil,
                              url: URL? = nil) -> UUID? {
        let payloadCount = (level == nil ? 0 : 1) + (connection == nil ? 0 : 1) + (audioOutput == nil ? 0 : 1)
        guard !suppressed, now.timeIntervalSinceReferenceDate.isFinite,
              duration.isFinite, duration > 0, duration <= 60, payloadCount <= 1 else { return nil }
        let resolvedKind: NoticeKind
        switch level?.kind {
        case .volume: resolvedKind = .volume
        case .brightness: resolvedKind = .brightness
        case .battery: resolvedKind = .battery
        case nil: resolvedKind = connection != nil ? .connectivity : (audioOutput != nil ? .audioOutput : kind)
        }
        guard canPresent(resolvedKind) else { return nil }
        // An output that is the device just connected: the connection's wings already say so.
        if let output = audioOutput?.name, ([current] + queue.map(\.notice)).contains(where: {
            $0?.connection?.connected == true && $0?.connection?.device.name == output
        }) { return nil }
        let effectiveDuration: TimeInterval = {
            guard let preferences else { return duration }
            switch resolvedKind {
            case .volume, .brightness: return preferences.hudDuration
            case .power, .lowPower, .connectivity, .focus: return preferences.statusDuration
            case .calendar: return preferences.calendarDuration
            case .media: return preferences.mediaDuration
            default: return duration
            }
        }()
        guard effectiveDuration.isFinite, effectiveDuration > 0, effectiveDuration <= 60 else { return nil }
        expire(at: now)
        let notice = Notice(id: UUID(), title: title, message: message,
                            deadline: now.addingTimeInterval(effectiveDuration), kind: resolvedKind, level: level,
                            connection: connection, audioOutput: audioOutput,
                            percent: percent.flatMap { (0...100).contains($0) ? $0 : nil }, active: active, device: device,
                            url: url?.isFileURL == true ? url : nil)
        if let connection, connection.connected {
            queue.removeAll { $0.notice.audioOutput?.name == connection.device.name }
            if current?.audioOutput?.name == connection.device.name { current = nil }
        }
        if resolvedKind.isHUD {
            if let current, !current.kind.isHUD {
                // A warning keeps the island; the level it would have shown is stale by the time the warning ends.
                guard current.kind.priority < NoticeKind.urgent else { return nil }
                queue.insert(Queued(notice: current, duration: max(1, current.deadline.timeIntervalSince(now)),
                                    staleAt: now.addingTimeInterval(Self.maximumWait)), at: 0)
            }
            current = notice
            return notice.id
        }
        if let current, current.subject == notice.subject {
            self.current = notice // the newer state of what is showing, with a fresh interval
            return notice.id
        }
        let entry = Queued(notice: notice, duration: effectiveDuration, staleAt: now.addingTimeInterval(Self.maximumWait))
        if let index = queue.firstIndex(where: { $0.notice.subject == notice.subject }) {
            queue[index] = entry
        } else {
            let index = queue.firstIndex { $0.notice.kind.priority < resolvedKind.priority } ?? queue.endIndex
            queue.insert(entry, at: index)
        }
        promote(at: now)
        return notice.id
    }

    public mutating func dismiss(id: UUID, at now: Date = Date()) {
        queue.removeAll { $0.notice.id == id }
        guard current?.id == id else { return }
        current = nil
        promote(at: now)
    }

    /// Whether `expire(at:)` would change anything; the app's once-a-second tick checks first, so an unchanged state does
    /// not wake every view that shows notices.
    public func expires(at now: Date) -> Bool {
        guard let current else { return !queue.isEmpty }
        return now >= current.deadline || queue.contains { now >= $0.staleAt }
    }

    public mutating func expire(at now: Date) {
        if let current, now >= current.deadline { self.current = nil }
        promote(at: now)
    }

    private mutating func promote(at now: Date) {
        queue.removeAll { now >= $0.staleAt }
        guard current == nil, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        let notice = next.notice
        current = Notice(id: notice.id, title: notice.title, message: notice.message,
                         deadline: now.addingTimeInterval(next.duration), kind: notice.kind,
                         level: notice.level, connection: notice.connection, audioOutput: notice.audioOutput,
                         percent: notice.percent, active: notice.active, device: notice.device, url: notice.url)
    }
}

public enum NotchGeometry {
    public static func frame(screen: CGRect, size: CGSize, centerX: CGFloat? = nil) -> CGRect? {
        guard screen.origin.x.isFinite, screen.origin.y.isFinite,
              screen.width.isFinite, screen.height.isFinite,
              size.width.isFinite, size.height.isFinite,
              screen.width > 0, screen.height > 0, size.width > 0, size.height > 0,
              size.width <= screen.width, size.height <= screen.height else { return nil }
        let center = centerX ?? screen.midX
        guard center.isFinite else { return nil }
        return CGRect(x: min(max(center - size.width / 2, screen.minX), screen.maxX - size.width),
                      y: screen.maxY - size.height, width: size.width, height: size.height)
    }
}
