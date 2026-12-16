import Foundation
import Testing
@testable import CamNotchCore

@Suite struct LiveActivityTests {
    @Test func helpersBelongToTheirAppAndSystemListenersAreIgnored() {
        let owners = CaptureApps.owners(of: ["com.google.Chrome.helper", "com.google.Chrome.helper.Renderer", "com.apple.corespeechd",
                                             "", "us.zoom.xos", "com.apple.VoiceMemos"])
        #expect(owners == ["com.google.Chrome", "us.zoom.xos", "com.apple.VoiceMemos"])
        #expect(CaptureApps.isCall("us.zoom.xos"))
        #expect(CaptureApps.isCall(CaptureApps.owner(of: "com.hnc.Discord.helper")))
        #expect(!CaptureApps.isCall("com.google.Chrome"))
        // A FaceTime call's microphone belongs to avconferenced: it is FaceTime, and a call.
        #expect(CaptureApps.owners(of: ["com.apple.avconferenced"]) == ["com.apple.FaceTime"])
        #expect(CaptureApps.isCall(CaptureApps.owner(of: "com.apple.avconferenced")))
    }

    @Test func aCallSeenAgainSoonAfterARestartKeepsItsStart() {
        let start = Date(timeIntervalSince1970: 1_000), quit = start + 600
        let saved = [CaptureResume(key: "call:com.apple.FaceTime", since: start, seen: quit)]
        #expect(CaptureResume.since("call:com.apple.FaceTime", now: quit + 20, saved: saved) == start)
        // Too long gone, another holder, or a record from the future: a new start.
        #expect(CaptureResume.since("call:com.apple.FaceTime", now: quit + 200, saved: saved) == quit + 200)
        #expect(CaptureResume.since("call:us.zoom.xos", now: quit + 20, saved: saved) == quit + 20)
        #expect(CaptureResume.since("call:com.apple.FaceTime", now: start - 5, saved: saved) == start - 5)
    }

    @Test func downloadPlaceholdersShowTheFinalName() {
        #expect(TransferName.display("photo.zip.download") == "photo.zip")
        #expect(TransferName.display("movie.mp4.crdownload") == "movie.mp4")
        #expect(TransferName.display("notes.txt") == "notes.txt")
        #expect(TransferName.display(".part") == ".part")
    }
}

@Test func callClockReadsTheTimeFaceTimeShows() {
    #expect(CallClock.elapsed(in: "FaceTime\u{00A0}Video 00:17") == 17)
    #expect(CallClock.elapsed(in: "FaceTime Audio 12:05") == 725)
    #expect(CallClock.elapsed(in: "Phone 1:02:03") == 3723)
    // A bare time may be a clock; malformed times are not durations.
    #expect(CallClock.elapsed(in: "10:30") == nil)
    #expect(CallClock.elapsed(in: "FaceTime Video") == nil)
    #expect(CallClock.elapsed(in: "Meeting 10:75") == nil)
    #expect(CallClock.elapsed(in: "Meeting 10:5") == nil)
    #expect(CallClock.elapsed(in: "Meeting :05") == nil)
}

@Test func callKindComesFromTheAppShowingTheCallItem() {
    #expect(CallKind(source: "com.apple.FaceTime", texts: ["Someone", "FaceTime Video 00:01"]) == .video)
    #expect(CallKind(source: "com.apple.mobilephone", texts: ["Someone", "Using Your iPhone"]) == .phone)
    #expect(CallKind(source: "com.apple.mobilephone", texts: ["Someone", "FaceTime Audio 00:02"]) == .audio)
    #expect(CallKind(source: "com.apple.mobilephone", texts: []) == .audio)
    #expect(CallKind(source: "us.zoom.xos", texts: ["Someone"]) == nil)
}
