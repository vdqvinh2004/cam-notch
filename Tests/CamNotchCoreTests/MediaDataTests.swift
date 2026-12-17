import Foundation
import Testing
@testable import CamNotchCore

private func line(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

@Test func adapterPayloadParsesMicrosArtworkAndCommands() {
    let now = Date(timeIntervalSince1970: 2_000)
    let art = Data([1, 2, 3])
    let media = MediaData(adapter: [
        "title": " Track ", "artist": "Artist", "album": "Album", "processIdentifier": 42,
        "bundleIdentifier": "com.apple.WebKit.GPU", "parentApplicationBundleIdentifier": "com.apple.Safari",
        "durationMicros": 180_000_000, "elapsedTimeMicros": 30_000_000, "timestampEpochMicros": 1_990_000_000,
        "playing": true, "artworkData": art.base64EncodedString(),
        "supportedCommands": [["id": 0, "enabled": true], ["id": 4, "enabled": false], ["id": 5]],
    ], at: now)
    #expect(media.title == "Track")
    #expect(media.identity.sourcePID == 42)
    #expect(media.sourceBundleID == "com.apple.Safari")
    #expect(media.duration == 180 && media.elapsed == 30)
    #expect(media.position(at: now) == 40)
    #expect(media.artwork == art)
    #expect(media.commands == [0, 5])
    #expect(media.supports(.previousTrack) && !media.supports(.nextTrack))
}

@Test func adapterValuesAreStrictBoundedAndNeverCoerced() {
    let now = Date(timeIntervalSince1970: 1_000)
    let media = MediaData(adapter: [
        "title": 42, "artist": String(repeating: "x", count: 4_097), "album": "Album",
        "durationMicros": true, "elapsedTimeMicros": -1, "playing": 1, "playbackRate": "1",
        "artworkData": "not base64!", "processIdentifier": -1, "timestampEpochMicros": 9_000_000_000_000_000,
    ], at: now)
    #expect(media.title.isEmpty && media.artist.isEmpty && media.album == "Album")
    #expect(media.duration == 0 && media.elapsed == 0)
    #expect(!media.playing)
    #expect(media.artwork == nil)
    #expect(media.identity.sourcePID == nil)
    #expect(media.sampledAt == now)
    #expect(media.commands == nil && media.supports(.nextTrack))
}

@Test func futureTimestampDoesNotFreezeProgressAndPauseDoesNotAdvance() {
    let now = Date(timeIntervalSince1970: 1_000)
    let playing = MediaData(adapter: ["durationMicros": 60_000_000, "elapsedTimeMicros": 50_000_000, "playing": true,
                                      "timestampEpochMicros": 5_000_000_000], at: now)
    #expect(playing.sampledAt == now)
    #expect(playing.position(at: now.addingTimeInterval(20)) == 60)
    let paused = MediaData(adapter: ["durationMicros": 60_000_000, "elapsedTimeMicros": 50_000_000, "playing": false], at: now)
    #expect(paused.position(at: now.addingTimeInterval(20)) == 50)
}

@Test func streamAppliesFullPayloadsDiffsAndRemovals() throws {
    var stream = MediaAdapterStream()
    let first = stream.apply(try line(["type": "data", "diff": false, "payload": ["title": "One", "artist": "A", "playing": true]]))
    #expect(first?.title == "One" && first?.playing == true)
    let diff = stream.apply(try line(["type": "data", "diff": true, "payload": ["playing": false, "artist": NSNull()]]))
    #expect(diff?.title == "One" && diff?.playing == false && diff?.artist == "")
    let replaced = stream.apply(try line(["type": "data", "diff": false, "payload": [:]]))
    #expect(replaced == .some(.empty) || replaced?.title == "")
}

@Test func streamIgnoresMalformedAndForeignLines() throws {
    var stream = MediaAdapterStream()
    _ = stream.apply(try line(["type": "data", "diff": false, "payload": ["title": "Kept"]]))
    #expect(stream.apply(Data("not json".utf8)) == nil)
    #expect(stream.apply(try line(["type": "error", "payload": ["title": "X"]])) == nil)
    #expect(stream.apply(try line(["type": "data", "diff": true, "payload": "x"])) == nil)
    #expect(stream.apply(try line(["type": "data", "diff": true, "payload": [:]]))?.title == "Kept")
}

@Test func playPauseWithoutAFreshPositionKeepsWhereTheTrackWas() throws {
    var stream = MediaAdapterStream()
    let start = Date(timeIntervalSince1970: 1_000)
    let micros = { (date: Date) in date.timeIntervalSince1970 * 1_000_000 }
    _ = stream.apply(try line(["type": "data", "diff": false, "payload": [
        "title": "One", "playing": true, "durationMicros": 200_000_000, "elapsedTimeMicros": 30_000_000,
        "timestampEpochMicros": micros(start)]]), at: start)
    // Paused 10 s later with the old sample: the line stays at 40 s, not back at 30 s.
    let paused = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": ["playing": false]]),
                                           at: start.addingTimeInterval(10)))
    #expect(!paused.playing && abs(paused.position(at: start.addingTimeInterval(60)) - 40) < 0.001)
    // Resumed a minute later, still without a position: it continues from 40 s, not ahead by the pause.
    let resumed = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": ["playing": true]]),
                                            at: start.addingTimeInterval(70)))
    #expect(abs(resumed.position(at: start.addingTimeInterval(71)) - 41) < 0.001)
    // A fresh position from the player always wins.
    let seeked = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": [
        "playing": false, "elapsedTimeMicros": 90_000_000, "timestampEpochMicros": micros(start.addingTimeInterval(72))]]),
                                           at: start.addingTimeInterval(72)))
    #expect(abs(seeked.position(at: start.addingTimeInterval(80)) - 90) < 0.001)
}

@Test func positionFollowsThePlayersSpeedAndTheAppsSeek() throws {
    var stream = MediaAdapterStream()
    let start = Date(timeIntervalSince1970: 1_000)
    let fast = try #require(stream.apply(try line(["type": "data", "diff": false, "payload": [
        "title": "Podcast", "playing": true, "playbackRate": 1.5, "durationMicros": 3_600_000_000,
        "elapsedTimeMicros": 0, "timestampEpochMicros": start.timeIntervalSince1970 * 1_000_000]]), at: start))
    #expect(abs(fast.position(at: start.addingTimeInterval(10)) - 15) < 0.001)
    // The app seeks to 100 s; an artwork-only diff must not take the line back to the old position.
    stream.seeked(to: 100, at: start.addingTimeInterval(20))
    let later = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": ["artist": "Host"]]),
                                          at: start.addingTimeInterval(21)))
    #expect(abs(later.position(at: start.addingTimeInterval(22)) - 103) < 0.001)
}

@Test func streamArtworkFollowsTheLinesThatCarryIt() throws {
    var stream = MediaAdapterStream()
    let start = Date(timeIntervalSince1970: 1_000)
    let art = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]), other = Data([9, 8, 7])
    func apply(_ diff: Bool, _ payload: [String: Any], at seconds: Double = 0) throws -> MediaData {
        try #require(stream.apply(try line(["type": "data", "diff": diff, "payload": payload]), at: start.addingTimeInterval(seconds)))
    }
    #expect(try apply(false, ["title": "One", "playing": true, "artworkData": art.base64EncodedString(),
                              "elapsedTimeMicros": 0, "timestampEpochMicros": start.timeIntervalSince1970 * 1_000_000]).artwork == art)
    #expect(try apply(true, ["artist": "A"], at: 1).artwork == art)
    let paused = try apply(true, ["playing": false], at: 10)
    #expect(paused.artwork == art && abs(paused.position(at: start.addingTimeInterval(20)) - 10) < 0.001)
    stream.seeked(to: 50, at: start.addingTimeInterval(11))
    let afterSeek = try apply(true, ["album": "B"], at: 12)
    #expect(afterSeek.artwork == art && abs(afterSeek.position(at: start.addingTimeInterval(13)) - 50) < 0.001)
    #expect(try apply(true, ["artworkData": art.base64EncodedString()]).artwork == art)
    #expect(try apply(false, ["title": "One", "artworkData": art.base64EncodedString()]).artwork == art)
    #expect(try apply(true, ["artworkData": other.base64EncodedString()]).artwork == other)
    for invalid in [NSNull(), "not base64!", 42] as [Any] {
        _ = try apply(true, ["artworkData": art.base64EncodedString()])
        #expect(try apply(true, ["artworkData": invalid]).artwork == nil)
        #expect(try apply(true, ["title": "Still"]).artwork == nil)
    }
    _ = try apply(true, ["artworkData": art.base64EncodedString()])
    #expect(try apply(false, ["title": "Two"]).artwork == nil)
}

@Test func oversizedArtworkReplacementClears() throws {
    var stream = MediaAdapterStream()
    let small = Data([1, 2, 3]).base64EncodedString()
    let big = Data(repeating: 0xAB, count: 5 * 1_024 * 1_024 + 3).base64EncodedString() // under 7 MiB of text, over 5 MiB
    _ = stream.apply(try line(["type": "data", "diff": false, "payload": ["title": "T", "artworkData": small]]))
    let replaced = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": ["artworkData": big]])))
    #expect(replaced.artwork == nil)
    #expect(MediaData(adapter: ["artworkData": big]).artwork == nil)
}

@Test func aNewStreamStartsWithoutTheOldArtwork() throws {
    let art = Data([4, 5, 6]).base64EncodedString()
    var stream = MediaAdapterStream()
    _ = stream.apply(try line(["type": "data", "diff": false, "payload": ["title": "T", "artworkData": art]]))
    stream = MediaAdapterStream() // as MediaProvider does on reconnect
    let first = try #require(stream.apply(try line(["type": "data", "diff": true, "payload": ["title": "T"]])))
    #expect(first.artwork == nil)
    #expect(stream.apply(try line(["type": "data", "diff": false, "payload": ["title": "T", "artworkData": art]]))?.artwork == Data([4, 5, 6]))
}
