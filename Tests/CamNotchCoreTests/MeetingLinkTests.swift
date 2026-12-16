import Foundation
import Testing
@testable import CamNotchCore

@Test func meetingLinksRequireHTTPHostWithoutCredentials() throws {
    let valid = try #require(URL(string: "https://meet.example.com/room"))
    #expect(MeetingLink.validated(valid) == valid)
    for value in ["file:///tmp/example", "javascript:alert(1)", "https:/missing-host", "https://user:pass@example.com/"] {
        #expect(MeetingLink.validated(URL(string: value)) == nil)
    }
    #expect(MeetingLink.validated(nil) == nil)
}

@Test func meetingLinksAreFoundInLocationAndNotes() {
    #expect(MeetingLink.detect(in: [nil, "Room 4", "Join: https://meet.google.com/abc-defg-hij please"])?.absoluteString
            == "https://meet.google.com/abc-defg-hij")
    #expect(MeetingLink.detect(in: ["https://us02web.zoom.us/j/123?pwd=x"])?.host == "us02web.zoom.us")
    // Other links are not meetings, and a look-alike host is refused.
    #expect(MeetingLink.detect(in: ["Agenda: https://example.com/doc", "https://zoom.us.evil.example/j/1"]) == nil)
    #expect(MeetingLink.detect(in: []) == nil)
}
