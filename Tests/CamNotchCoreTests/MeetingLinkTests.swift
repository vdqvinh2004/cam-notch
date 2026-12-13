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
