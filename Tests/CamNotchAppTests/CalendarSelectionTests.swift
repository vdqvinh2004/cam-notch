import Foundation
import Testing
@testable import CamNotch
import CamNotchCore

@Test @MainActor func calendarSelectionHidesUnknownAndCorruptChoices() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = CalendarProvider(defaults: defaults)
    #expect(initial.isCalendarIncluded("any"))
    let encoded: Data? = CalendarVisibility.encode(["allowed"])
    let data = try #require(encoded)
    defaults.set(data, forKey: "calendar.included.v1")
    let selected = CalendarProvider(defaults: defaults)
    #expect(selected.isCalendarIncluded("allowed"))
    #expect(!selected.isCalendarIncluded("new-calendar"))
    defaults.set(Data("invalid".utf8), forKey: "calendar.included.v1")
    let corrupt = CalendarProvider(defaults: defaults)
    #expect(corrupt.selectionInvalid)
    #expect(!corrupt.isCalendarIncluded("allowed"))
    defaults.removeObject(forKey: "calendar.included.v1")
    defaults.set(data, forKey: "calendar.excluded.v1")
    let legacy = CalendarProvider(defaults: defaults)
    #expect(legacy.selectionInvalid)
    #expect(!legacy.isCalendarIncluded("allowed"))
    initial.stop(); selected.stop(); corrupt.stop(); legacy.stop()
}
