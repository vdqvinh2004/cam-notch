import Foundation

public struct CalendarStartAlerts {
    public struct Event: Sendable {
        public let id: String
        public let start: Date
        public init(id: String, start: Date) { self.id = id; self.start = start }
    }

    private var previous: Date?
    private var delivered: [String: Date] = [:]
    public init() {}

    public mutating func reset() {
        previous = nil
        delivered.removeAll()
    }

    public mutating func observe(_ events: [Event], now: Date) -> Int {
        guard now.timeIntervalSinceReferenceDate.isFinite else { reset(); return 0 }
        let last = previous
        previous = now
        delivered = delivered.filter { now.timeIntervalSince($0.value) < 172_800 }
        guard let last, now > last, now.timeIntervalSince(last) <= 5 else { return 0 }
        var count = 0
        for event in events.prefix(100) {
            guard !event.id.isEmpty, event.id.utf8.count <= 1_024,
                  event.start.timeIntervalSinceReferenceDate.isFinite,
                  event.start > last, event.start <= now,
                  delivered[event.id] == nil else { continue }
            // shortcut: cap in-memory deduplication; restart the app if 1,024 alerts accumulate in two days.
            guard delivered.count < 1_024 else { break }
            delivered[event.id] = event.start
            count += 1
        }
        return count
    }
}
