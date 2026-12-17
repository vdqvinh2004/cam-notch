import AppKit
import EventKit
import Observation
import CamNotchCore

struct CalendarChoice: Identifiable, Equatable {
    let id: String
    let title: String
    let account: String
    let color: NSColor
}

struct CalendarEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendarName: String
    let calendarColor: NSColor
    let meetingURL: URL?
}

/// The timed entries `CalendarMilestones` observes every tick, rebuilt only when the ordered timed ids or dates change.
/// Keeps no copy of the entries, so titles, links and colours are not retained here.
struct CalendarMilestoneInput {
    private(set) var events: [CalendarMilestones.Event] = []

    /// Returns whether the events were rebuilt.
    @discardableResult mutating func update(_ entries: [CalendarEntry]) -> Bool {
        let timed = entries.lazy.filter { !$0.allDay }
        guard !events.elementsEqual(timed, by: { $0.id == $1.id && $0.start == $1.start && $0.end == $1.end }) else { return false }
        events = Array(timed.map { CalendarMilestones.Event(id: $0.id, start: $0.start, end: $0.end) })
        return true
    }
}

@MainActor @Observable
final class CalendarProvider {
    private(set) var entries: [CalendarEntry] = [] { didSet { milestoneInput.update(entries) } }
    @ObservationIgnored private(set) var milestoneInput = CalendarMilestoneInput()
    private(set) var upcomingHiddenCount = 0
    private(set) var authorized = false
    private(set) var requesting = false
    private(set) var revision = 0
    private(set) var calendars: [CalendarChoice] = []
    private(set) var includedCalendarIDs: Set<String> = []
    private(set) var selectionConfigured = false
    private(set) var selectionInvalid = false
    var error: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let key = "calendar.included.v1"
        selectionConfigured = defaults.object(forKey: key) != nil
        if !selectionConfigured && defaults.object(forKey: "calendar.excluded.v1") != nil {
            selectionInvalid = true
        } else if selectionConfigured && defaults.data(forKey: key) == nil {
            selectionInvalid = true
        } else if let selection = CalendarVisibility.decode(defaults.data(forKey: key)) {
            includedCalendarIDs = selection
        } else {
            selectionInvalid = true
        }
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
    }

    func requestAccess() async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        do {
            authorized = try await store.requestFullAccessToEvents()
            if authorized { error = nil; refresh() }
            else { error = tr("Calendar access was not granted. You can change this in System Settings.") }
        } catch { self.error = error.localizedDescription }
    }

    func recheckAuthorization() {
        #if CAMNOTCH_QA
        if Self.qaFrozen { return }
        #endif
        let allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        if authorized && !allowed {
            authorized = false
            entries = []
            calendars = []
            upcomingHiddenCount = 0
            revision &+= 1
        }
    }

    func refresh() {
        #if CAMNOTCH_QA
        if Self.qaFrozen { return }
        #endif
        revision &+= 1
        authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard authorized else { entries = []; calendars = []; upcomingHiddenCount = 0; return }
        let available = store.calendars(for: .event)
        calendars = available.map { CalendarChoice(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title,
                                                   color: NSColor(cgColor: $0.cgColor) ?? .secondaryLabelColor) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let selected = selectedCalendars(from: available)
        guard !selected.isEmpty else { entries = []; upcomingHiddenCount = 0; return }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(604_800)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: selected)
        let events = store.events(matching: predicate).filter { $0.endDate > now }
        entries = makeEntries(events)
        upcomingHiddenCount = max(0, events.count - 100)
    }

    func entries(on day: Date, calendar: Calendar) -> (entries: [CalendarEntry], hidden: Int) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let interval = calendar.dateInterval(of: .day, for: day) else { return ([], 0) }
        let selected = selectedCalendars(from: store.calendars(for: .event))
        guard !selected.isEmpty else { return ([], 0) }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: selected)
        let events = store.events(matching: predicate).filter { $0.startDate < interval.end && $0.endDate > interval.start }
        return (makeEntries(events), max(0, events.count - 100))
    }

    func isCalendarIncluded(_ id: String) -> Bool {
        !selectionInvalid && (!selectionConfigured || includedCalendarIDs.contains(id))
    }

    func setCalendar(_ id: String, included: Bool) {
        guard !selectionInvalid, calendars.contains(where: { $0.id == id }) else { return }
        var next = selectionConfigured ? includedCalendarIDs : Set(calendars.map(\.id))
        if included { next.insert(id) } else { next.remove(id) }
        guard let data = CalendarVisibility.encode(next) else { error = tr("Calendar selection could not be saved."); return }
        defaults.set(data, forKey: "calendar.included.v1")
        includedCalendarIDs = next
        selectionConfigured = true
        refresh()
    }

    func resetCalendarSelection() {
        guard let data = CalendarVisibility.encode(Set(calendars.map(\.id))) else { error = tr("Calendar selection could not be saved."); return }
        defaults.set(data, forKey: "calendar.included.v1")
        includedCalendarIDs = Set(calendars.map(\.id))
        selectionConfigured = true
        selectionInvalid = false
        refresh()
    }

    private func selectedCalendars(from available: [EKCalendar]) -> [EKCalendar] {
        available.filter { isCalendarIncluded($0.calendarIdentifier) }
    }

    /// The link Calendar's own Join button opens (`conferenceURLForDisplay`, private, read only when present), else a meeting
    /// link found in the URL, location or notes, else the event's URL.
    private static func meetingURL(_ event: EKEvent) -> URL? {
        let conference = NSSelectorFromString("conferenceURLForDisplay")
        if event.responds(to: conference), let url = MeetingLink.validated(event.value(forKey: "conferenceURLForDisplay") as? URL) {
            return url
        }
        return MeetingLink.detect(in: [event.url?.absoluteString, event.location, event.notes]) ?? MeetingLink.validated(event.url)
    }

    private func makeEntries(_ events: [EKEvent]) -> [CalendarEntry] {
        events.sorted { $0.startDate < $1.startDate }
            .prefix(100)
            .map { event in
                let url = Self.meetingURL(event)
                return CalendarEntry(id: "\(event.calendarItemIdentifier):\(event.startDate.timeIntervalSinceReferenceDate)",
                                     title: event.title ?? tr("Untitled event"), start: event.startDate,
                                     end: event.endDate, allDay: event.isAllDay,
                                     calendarName: event.calendar.title,
                                     calendarColor: NSColor(cgColor: event.calendar.cgColor) ?? .secondaryLabelColor,
                                     meetingURL: url)
            }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        entries = []
        upcomingHiddenCount = 0
        calendars = []
    }
}

#if CAMNOTCH_QA
extension CalendarProvider {
    /// QA builds only: one event in place of the calendar's.
    static var qaFrozen = false
    func qaShow(_ entry: CalendarEntry) { Self.qaFrozen = true; stop(); authorized = true; selectionInvalid = false; entries = [entry] }
}
#endif
