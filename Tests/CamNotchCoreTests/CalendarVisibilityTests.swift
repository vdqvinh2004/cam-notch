import Foundation
import Testing
@testable import CamNotchCore

@Test func calendarVisibilityRoundTripsAndRejectsCorruption() throws {
    #expect(CalendarVisibility.decode(nil) == [])
    let excluded: Set<String> = ["calendar-a", "calendar-b"]
    let encoded = try #require(CalendarVisibility.encode(excluded))
    #expect(CalendarVisibility.decode(encoded) == excluded)
    #expect(CalendarVisibility.decode(Data("invalid".utf8)) == nil)
    #expect(CalendarVisibility.decode(Data(#"["same","same"]"#.utf8)) == nil)
    #expect(CalendarVisibility.decode(Data(repeating: 0, count: 1_048_577)) == nil)
    #expect(CalendarVisibility.encode([""]) == nil)
    #expect(CalendarVisibility.encode([String(repeating: "x", count: 1_025)]) == nil)
}
