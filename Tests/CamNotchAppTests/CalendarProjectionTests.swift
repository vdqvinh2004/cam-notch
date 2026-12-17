import AppKit
import Foundation
import Testing
@testable import CamNotch
import CamNotchCore

// Synthetic entries only: no EKEventStore, CalendarProvider or AppModel is created.

private let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

/// A fresh instance on every call, as each EventKit refresh makes; every 10th entry is all-day.
private func entry(_ index: Int, start: Double? = nil, end: Double? = nil, allDay: Bool? = nil, title: String? = nil) -> CalendarEntry {
    let begin = start ?? Double(index * 7)
    return CalendarEntry(id: "event-\(index):\(begin)", title: title ?? "Event \(index)",
                         start: base.addingTimeInterval(begin), end: base.addingTimeInterval(end ?? begin + 120),
                         allDay: allDay ?? index.isMultiple(of: 10), calendarName: "Work",
                         calendarColor: NSColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1), meetingURL: nil)
}

private func fixture() -> [CalendarEntry] { (0..<100).map { entry($0) } }

/// The projection `AppModel.tick` built on every tick before the cache.
private func original(_ entries: [CalendarEntry]) -> [CalendarMilestones.Event] {
    entries.filter { !$0.allDay }.map { CalendarMilestones.Event(id: $0.id, start: $0.start, end: $0.end) }
}

private func same(_ lhs: [CalendarMilestones.Event], _ rhs: [CalendarMilestones.Event]) -> Bool {
    lhs.elementsEqual(rhs) { $0.id == $1.id && $0.start == $1.start && $0.end == $1.end }
}

private struct Run { var reads = 0, originalBuilds = 0, rebuilds = 0, refreshes = 0, alerts = 0, mismatches = 0 }

/// Mirrors `AppModel.tick`: 1 s ticks, the gate (`authorized && !selectionInvalid`) before the read, a refresh every 60 ticks.
/// Feeds the cached and the original projection into two separate `CalendarMilestones` and compares every alert.
private func simulate(ticks: Int = 600, gate: (Int) -> Bool = { _ in true }, refresh: (Int) -> [CalendarEntry]) -> Run {
    var run = Run()
    var input = CalendarMilestoneInput()
    var cachedGate = CalendarMilestones(), originalGate = CalendarMilestones()
    var current = refresh(0)
    if input.update(current) { run.rebuilds += 1 }
    for tick in 1...ticks {
        let now = base.addingTimeInterval(Double(tick))
        if gate(tick) {
            let cached = input.events
            let old = original(current)
            run.reads += 1; run.originalBuilds += 1
            if !same(cached, old) { run.mismatches += 1 }
            let cachedAlerts = cachedGate.observe(cached, at: now, leadMinutes: 1)
            let originalAlerts = originalGate.observe(old, at: now, leadMinutes: 1)
            if cachedAlerts != originalAlerts { run.mismatches += 1 }
            run.alerts += cachedAlerts.reduce(0) { $0 + $1.count }
        } else { cachedGate.reset(); originalGate.reset() }
        if tick.isMultiple(of: 60) {
            current = refresh(tick)
            run.refreshes += 1
            if input.update(current) { run.rebuilds += 1 }
        }
    }
    return run
}

@Test func calendarProjectionBuildsOnceAcrossEquivalentRefreshes() {
    let run = simulate { _ in fixture() }
    #expect(run.reads == 600)
    #expect(run.originalBuilds == 600) // the old tick rebuilt the projection on every read
    #expect(run.refreshes == 10)
    #expect(run.rebuilds == 1) // the initial projection only; 10 equivalent refreshes rebuild nothing
    #expect(run.mismatches == 0)
    #expect(run.alerts > 0) // events start, end and reach their lead time inside the window, some exactly on a tick
}

@Test func calendarProjectionRebuildsOnEffectiveEditsOnly() {
    let run = simulate(gate: { !(450..<480).contains($0) }) { tick in
        var entries = fixture()
        switch tick {
        case 120: entries[1] = entry(1, title: "Renamed") // not part of the projection
        case 180: entries[2] = entry(2, start: 14 + 200) // moved start; like EventKit ids, the id embeds the start
        case 240: entries[10] = entry(10, allDay: false) // all-day becomes timed
        case 300: entries[3] = entry(3, allDay: true) // timed becomes all-day
        case 360: entries[4] = entry(4, end: 28 + 400) // changed end, same id
        case 420: entries.swapAt(5, 6) // reordered
        case 480: entries = [] // access revoked or no calendar selected
        default: break
        }
        return entries
    }
    // Refreshes at 60…600: 60, 120 and 600 are equivalent; 180–540 (7) each differ from the one before, 540 restoring the fixture.
    #expect(run.refreshes == 10)
    #expect(run.rebuilds == 1 + 7)
    #expect(run.reads == 570) // 30 ticks gated off by an invalid selection
    #expect(run.mismatches == 0)
}

@Test func calendarProjectionClearsImmediately() {
    var input = CalendarMilestoneInput()
    func rebuilt(_ entries: [CalendarEntry]) -> Bool { input.update(entries) } // #expect cannot call a mutating member
    #expect(input.events.isEmpty)
    #expect(!rebuilt([])) // starts empty, nothing to build
    #expect(rebuilt(fixture()))
    #expect(same(input.events, original(fixture())))
    #expect(input.events.count == 90)
    #expect(rebuilt([])) // revocation sets entries to [] before the next tick reads
    #expect(input.events.isEmpty)
    #expect(!rebuilt([entry(0, allDay: true)])) // empty to all-day only: the projection stays empty
    #expect(input.events.isEmpty)
    #expect(!rebuilt([entry(0, allDay: true)]))
    #expect(!rebuilt([])) // all-day only to empty
    #expect(rebuilt([entry(1)]))
    #expect(rebuilt([entry(0, allDay: true)])) // timed to all-day only clears at once
    #expect(input.events.isEmpty)
}

@Test func calendarProjectionIgnoresMetadataAndAllDayChanges() {
    var input = CalendarMilestoneInput()
    func rebuilt(_ entries: [CalendarEntry]) -> Bool { input.update(entries) }
    #expect(rebuilt(fixture()))
    #expect(Mirror(reflecting: input).children.map(\.label) == ["events"]) // no retained entries, titles or links
    var edited = fixture().map { old in
        CalendarEntry(id: old.id, title: "Edited", start: old.start, end: old.end, allDay: old.allDay, calendarName: "Home",
                      calendarColor: .systemRed, meetingURL: URL(string: "https://example.com/join"))
    }
    #expect(!rebuilt(edited)) // title, calendar, colour and link edits only
    edited.swapAt(9, 10) // a timed and an all-day entry trade places; the timed order is unchanged
    edited.append(entry(200, allDay: true))
    edited.remove(at: 20) // an all-day entry
    #expect(!rebuilt(edited))
    #expect(same(input.events, original(edited)))
    #expect(same(input.events, original(fixture())))
}

@Test func calendarProjectionRebuildsOnTimedOrderAndDates() {
    var input = CalendarMilestoneInput()
    func rebuilt(_ entries: [CalendarEntry]) -> Bool { input.update(entries) }
    func check(_ entries: [CalendarEntry]) -> Bool { rebuilt(entries) && same(input.events, original(entries)) }
    var entries = fixture()
    #expect(check(entries))
    entries.swapAt(1, 2) // two timed entries reordered
    #expect(check(entries))
    entries[3] = entry(3, start: 21, end: 999) // same id, new end
    #expect(check(entries))
    entries[4] = CalendarEntry(id: "renamed-id", title: "Event 4", start: entries[4].start, end: entries[4].end, allDay: false,
                               calendarName: "Work", calendarColor: .systemBlue, meetingURL: nil)
    #expect(check(entries))
    entries[5] = entry(5, start: 36, end: 155) // start moved by one second; like EventKit ids, the id embeds the start
    #expect(check(entries))
    entries.removeLast() // a timed entry dropped from the end
    #expect(check(entries))
    entries.append(entry(301)) // a timed entry added at the end
    #expect(check(entries))
    #expect(!rebuilt(entries))
}

@Test func calendarProjectionBuildsOnceAcrossMetadataOnlyRefreshes() {
    let run = simulate { tick in
        fixture().map { old in
            CalendarEntry(id: old.id, title: "Edit \(tick)", start: old.start, end: old.end, allDay: old.allDay,
                          calendarName: "Calendar \(tick)", calendarColor: tick.isMultiple(of: 120) ? .systemRed : .systemBlue,
                          meetingURL: URL(string: "https://example.com/\(tick)"))
        } + [entry(500 + tick, allDay: true)] // a different all-day entry on every refresh
    }
    #expect(run.reads == 600)
    #expect(run.refreshes == 10)
    #expect(run.rebuilds == 1)
    #expect(run.mismatches == 0)
    #expect(run.alerts > 0)
}
