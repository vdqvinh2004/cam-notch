import Foundation

public struct PowerAlertGate: Sendable {
    public enum Change: String, Sendable { case connected, disconnected, lowPowerOn, lowPowerOff, fullyCharged }
    private var previous: (onAC: Bool, lowPower: Bool, percentage: Int)?
    private var fullDelivered = false
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func observe(onAC: Bool, lowPower: Bool, percentage: Int?) -> [Change] {
        guard let percentage, (0...100).contains(percentage) else { return [] }
        defer { previous = (onAC, lowPower, percentage) }
        guard let previous else { fullDelivered = onAC && percentage == 100; return [] }
        var result: [Change] = []
        if previous.onAC != onAC { result.append(onAC ? .connected : .disconnected) }
        if previous.lowPower != lowPower { result.append(lowPower ? .lowPowerOn : .lowPowerOff) }
        if !onAC || percentage <= 97 { fullDelivered = false }
        if onAC && percentage == 100 && !fullDelivered { result.append(.fullyCharged); fullDelivered = true }
        return result
    }
}

public struct PeripheralLowAlerts: Sendable {
    public struct Warning: Equatable, Sendable {
        public enum Channel: String, Sendable { case device, left, right, caseBattery }
        public let device: ConnectedPeripheral
        public let channel: Channel
        public let percentage: Int
    }
    private var delivered: [String: Set<Warning.Channel>] = [:]
    private var threshold: Int?
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func observe(_ devices: [ConnectedPeripheral], threshold: Int) -> [Warning] {
        let limit = min(50, max(5, threshold))
        if self.threshold != limit { delivered.removeAll(); self.threshold = limit }
        // Retain episode latches across reconnect/cache gaps; bound identities for a long-running session.
        if delivered.count > 128 {
            let ids = Set(devices.prefix(64).map(\.id))
            delivered = delivered.filter { ids.contains($0.key) }
        }
        var result: [Warning] = []
        for device in devices.prefix(64) {
            let channels: [(Warning.Channel, Int?)] = [(.device, device.battery.single), (.left, device.battery.left),
                (.right, device.battery.right), (.caseBattery, device.battery.caseLevel)]
            for (channel, percentage) in channels {
                guard let percentage else { continue } // Missing/cache gaps do not rearm.
                if percentage >= limit + 3 { delivered[device.id, default: []].remove(channel) }
                if percentage < limit, !delivered[device.id, default: []].contains(channel) {
                    delivered[device.id, default: []].insert(channel)
                    result.append(Warning(device: device, channel: channel, percentage: percentage))
                }
            }
        }
        return result
    }
}

public struct CalendarMilestones: Sendable {
    public struct Event: Sendable {
        public let id: String
        public let start: Date
        public let end: Date
        public init(id: String, start: Date, end: Date) { self.id = id; self.start = start; self.end = end }
    }
    public enum Stage: String, Hashable, Sendable { case upcoming, starting, ended }
    public struct Alert: Equatable, Sendable { public let stage: Stage; public let count: Int }
    private var previous: Date?
    private var delivered: [String: Date] = [:]
    private var lastEvents: [String: Event] = [:]
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func observe(_ events: [Event], at now: Date, leadMinutes: Int) -> [Alert] {
        let snapshot = Dictionary(events.prefix(100).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        defer { lastEvents = snapshot }
        let last = previous
        previous = now
        delivered = delivered.filter { now.timeIntervalSince($0.value) >= 0 && now.timeIntervalSince($0.value) < 172_800 }
        guard let last, now > last, now.timeIntervalSince(last) <= 5 else { return [] }
        var counts: [Stage: Int] = [:]
        let justEnded = lastEvents.values.filter { snapshot[$0.id] == nil && $0.end > last && $0.end <= now }
        for event in (Array(snapshot.values) + justEnded) where !event.id.isEmpty && event.id.utf8.count <= 1024 && event.end >= event.start {
            for (stage, deadline) in [(Stage.upcoming, event.start.addingTimeInterval(-Double(min(120, max(0, leadMinutes))) * 60)),
                                      (.starting, event.start), (.ended, event.end)] {
                // Most deadlines fall outside the window, so check it before building the key string.
                guard deadline > last, deadline <= now, delivered.count < 2048 else { continue }
                let key = "\(event.id)|\(stage.rawValue)|\(deadline.timeIntervalSinceReferenceDate)"
                guard delivered[key] == nil else { continue }
                delivered[key] = now
                counts[stage, default: 0] += 1
            }
        }
        return [Stage.upcoming, .starting, .ended].compactMap { stage in
            counts[stage].map { Alert(stage: stage, count: $0) }
        }
    }
}

public struct HourlyAlertGate: Sendable {
    private var previous: Date?
    public init() {}
    public mutating func reset() { previous = nil }
    public mutating func observe(at now: Date, calendar: Calendar) -> Bool {
        defer { previous = now }
        guard let previous, now > previous, now.timeIntervalSince(previous) <= 5,
              let boundary = calendar.dateInterval(of: .hour, for: now)?.start else { return false }
        return boundary > previous && boundary <= now
    }
}
