import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@Test func olderSavedPreferencesKeepTheirValuesAndGainNewDefaults() throws {
    let saved = Data(#"{"showNotch":true,"expandOnHover":false,"translucent":false,"displayMode":"built-in","timerSound":false,"batteryAlerts":true,"lowBatteryThreshold":30}"#.utf8)
    let preferences = try JSONDecoder().decode(Preferences.self, from: saved)
    #expect(!preferences.expandOnHover && !preferences.translucent)
    #expect(preferences.displayMode == "built-in" && preferences.lowBatteryThreshold == 30)
    #expect(preferences.mediaActivity && preferences.eventActivity && preferences.swipeGestures && preferences.haptics && !preferences.hideInFullScreen)
    #expect(!preferences.compactIsland) // names show until the owner chooses the compact island
}

@Test func malformedValueFallsBackWithoutDroppingOtherSettings() throws {
    let saved = Data(#"{"expandOnHover":false,"eventActivity":"future-mode","haptics":false}"#.utf8)
    let preferences = try JSONDecoder().decode(Preferences.self, from: saved)
    #expect(preferences.eventActivity)
    #expect(!preferences.expandOnHover && !preferences.haptics)
    var changed = preferences
    changed.mediaActivity = false
    #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(changed)) == changed)
}
