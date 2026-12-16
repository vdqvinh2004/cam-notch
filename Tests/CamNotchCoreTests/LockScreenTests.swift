import Foundation
import Testing
@testable import CamNotchCore

@Suite struct LockScreenTests {
    @Test func defaultsShowNothing() {
        let preferences = LockScreenPreferences()
        #expect(!preferences.widgets && !preferences.keepAwake && !preferences.calendar)
        #expect(!preferences.showsMedia(hasTrack: true, playing: true, pausedSince: nil, now: Date()))
    }

    @Test func olderOrHostileSettingsDecodeSafely() {
        // Keys of settings no longer offered (position, idle time, style) are ignored.
        let stored = #"{"widgets":true,"offset":9000,"idleMinutes":-3,"keepAwake":"x","mediaStyle":"frosted"}"#
        let value = LockScreenPreferences.decode(Data(stored.utf8))
        #expect(value.widgets && !value.keepAwake)
        #expect(LockScreenPreferences.decode(Data("[]".utf8)) == LockScreenPreferences())
        #expect(LockScreenPreferences.decode(Data(repeating: 32, count: 5_000)) == LockScreenPreferences())
    }

    @Test func pausedPlayerHidesAfterIdleDuration() {
        var preferences = LockScreenPreferences()
        preferences.widgets = true
        let paused = Date(timeIntervalSince1970: 1_000)
        #expect(preferences.showsMedia(hasTrack: true, playing: true, pausedSince: nil, now: paused))
        #expect(preferences.showsMedia(hasTrack: true, playing: false, pausedSince: paused, now: paused.addingTimeInterval(599)))
        #expect(!preferences.showsMedia(hasTrack: true, playing: false, pausedSince: paused, now: paused.addingTimeInterval(600)))
        #expect(!preferences.showsMedia(hasTrack: false, playing: true, pausedSince: nil, now: paused))
        preferences.nowPlaying = false
        #expect(!preferences.showsMedia(hasTrack: true, playing: true, pausedSince: nil, now: paused))
    }
}
