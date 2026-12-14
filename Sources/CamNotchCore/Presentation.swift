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
        pending.removeAll { !settings.allowsDuringFocus($0.notice.kind) }
        if let current, !settings.allowsDuringFocus(current.kind) { self.current = nil }
    }
    public func canPresent(_ kind: NoticeKind) -> Bool {
        !suppressed && (!focusRestricted || (preferences ?? NoticePreferences()).allowsDuringFocus(kind))
    }
    public mutating func setSuppressed(_ value: Bool) {
        suppressed = value
        if value { clear() }
    }
    public mutating func clear() { current = nil; pending.removeAll() }
    public mutating func dismiss(kind: NoticeKind) {
        pending.removeAll { $0.notice.kind == kind }
        if current?.kind == kind { current = nil }
    }
    private struct PendingNotice: Sendable {
        let notice: Notice
        let expiresAt: Date
        let durationOnPresentation: TimeInterval?
    }
    // One latest notice per kind; only output notices queued behind connectivity get a fresh display interval.
    private var pending: [PendingNotice] = []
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
        if let output = audioOutput?.name, ([current] + pending.map(\.notice)).contains(where: {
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
            pending.removeAll { $0.notice.audioOutput?.name == connection.device.name }
            if current?.audioOutput?.name == connection.device.name { current = nil }
        }
        let connectionWaiting = current?.kind == .connectivity || pending.contains { $0.notice.kind == .connectivity }
        pending.removeAll { $0.notice.kind == resolvedKind }
        if let current, current.kind != resolvedKind {
            let deferred = current.kind == .audioOutput && resolvedKind == .connectivity
            pending.append(PendingNotice(notice: current,
                                         expiresAt: deferred ? now.addingTimeInterval(60) : current.deadline,
                                         durationOnPresentation: deferred ? max(0.1, current.deadline.timeIntervalSince(now)) : nil))
        }
        current = nil
        let deferred = resolvedKind == .audioOutput && connectionWaiting
        pending.append(PendingNotice(notice: notice,
                                     expiresAt: deferred ? now.addingTimeInterval(60) : notice.deadline,
                                     durationOnPresentation: deferred ? effectiveDuration : nil))
        promote(at: now)
        return notice.id
    }

    public mutating func dismiss(id: UUID, at now: Date = Date()) {
        pending.removeAll { $0.notice.id == id }
        guard current?.id == id else { return }
        current = nil
        promote(at: now)
    }

    /// Whether `expire(at:)` would change anything; the app's once-a-second tick checks first, so an unchanged state does
    /// not wake every view that shows notices.
    public func expires(at now: Date) -> Bool {
        current.map { now >= $0.deadline } ?? !pending.isEmpty || pending.contains { now >= $0.expiresAt }
    }

    public mutating func expire(at now: Date) {
        if let current, now >= current.deadline { self.current = nil }
        promote(at: now)
    }

    private mutating func promote(at now: Date) {
        pending.removeAll { now >= $0.expiresAt }
        guard current == nil, !pending.isEmpty else { return }
        // On equal priority the newest arrival wins, including after an interruption.
        var selected = pending.startIndex
        for index in pending.indices where pending[index].notice.kind.priority >= pending[selected].notice.kind.priority {
            selected = index
        }
        let next = pending.remove(at: selected)
        if let duration = next.durationOnPresentation {
            let notice = next.notice
            current = Notice(id: notice.id, title: notice.title, message: notice.message,
                             deadline: now.addingTimeInterval(duration), kind: notice.kind,
                             level: notice.level, connection: notice.connection, audioOutput: notice.audioOutput,
                             percent: notice.percent, active: notice.active, device: notice.device, url: notice.url)
        } else { current = next.notice }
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
