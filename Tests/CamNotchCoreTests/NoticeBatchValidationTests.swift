import Foundation
import Testing
@testable import CamNotchCore

@Test func decibelIsOptionalValidatedAndVolumeOnly() {
    #expect(NoticeLevel(kind: .volume, value: 0.5, decibels: -35)?.decibels == -35)
    #expect(NoticeLevel(kind: .volume, value: 0.5, decibels: .nan)?.decibels == nil)
    #expect(NoticeLevel(kind: .volume, value: 0.5, decibels: 1e30)?.decibels == nil)
    #expect(NoticeLevel(kind: .brightness, value: 0.5, decibels: -35)?.decibels == nil)
}

@Test func invalidConfiguredDurationCannotPublishNotice() {
    var preferences = NoticePreferences()
    preferences.hudDuration = .nan
    var notices = NoticeState()
    notices.configure(preferences)
    let invalid = notices.show(title: "Volume", message: "", now: Date(), duration: 1.5, kind: .volume)
    #expect(invalid == nil)
    #expect(notices.current == nil)
}

@Test func focusPolicyUpdateDropsNowDisallowedCurrentAndQueuedContent() {
    var notices = NoticeState()
    let now = Date(timeIntervalSince1970: 80_000)
    _ = notices.show(title: "Track", message: "Private", now: now, duration: 10, kind: .media)
    _ = notices.show(title: "Calendar", message: "Private", now: now, duration: 10, kind: .calendar)
    notices.setFocusRestricted(true)
    #expect(notices.current == nil)
    notices.setFocusRestricted(false)
    notices.expire(at: now.addingTimeInterval(1))
    #expect(notices.current == nil)
    var settings = NoticePreferences(); settings.focusBattery = false
    notices.configure(settings); notices.setFocusRestricted(true)
    let battery = notices.show(title: "Low battery", message: "", now: now, duration: 8, kind: .battery)
    #expect(battery == nil)
}
