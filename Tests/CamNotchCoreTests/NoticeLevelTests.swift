import Foundation
import Testing
@testable import CamNotchCore

@Test func noticeLevelsValidateAndSurviveNoticeReplacement() throws {
    #expect(NoticeLevel(kind: .volume, value: .nan) == nil)
    #expect(NoticeLevel(kind: .volume, value: .infinity) == nil)
    #expect(NoticeLevel(kind: .volume, value: -0.01) == nil)
    #expect(NoticeLevel(kind: .volume, value: 1.01) == nil)
    let level = try #require(NoticeLevel(kind: .volume, value: 0.46, muted: true))
    var state = NoticeState()
    let first = state.show(title: "Muted", message: "", now: Date(), duration: 1.5, level: level)
    #expect(first != nil)
    #expect(state.current?.level == level)
    let now = Date()
    _ = state.show(title: "Timer finished", message: "Done", now: now, duration: 8)
    #expect(state.current?.level == level) // an announcement waits for the HUD
    state.expire(at: now.addingTimeInterval(1.5))
    #expect(state.current?.level == nil)
    #expect(NoticeLevel(kind: .volume, value: 0)?.value == 0)
    #expect(NoticeLevel(kind: .volume, value: 1)?.value == 1)
}

@Test func noticeEntranceUsesPreviousMeasuredLevelNotZeroOrNewValue() throws {
    let decrease = try #require(NoticeLevel(kind: .volume, value: 0.4, previousValue: 0.6))
    #expect(decrease.initialValue == 0.6)
    #expect(decrease.displayValue == 0.4)
    let muted = try #require(NoticeLevel(kind: .volume, value: 0.4, muted: true, previousValue: 0.4))
    #expect(muted.initialValue == 0.4)
    #expect(muted.displayValue == 0)
    #expect(NoticeLevel(kind: .volume, value: 0.4)?.initialValue == 0.4)
    #expect(NoticeLevel(kind: .volume, value: 0.4, previousValue: .nan) == nil)
    #expect(NoticeLevel(kind: .volume, value: 0.4, previousValue: -1) == nil)
}

@Test func brightnessAndBatteryShareMeasuredEntranceLevels() throws {
    for kind in [NoticeLevel.Kind.brightness, .battery] {
        let level = try #require(NoticeLevel(kind: kind, value: 0.15, muted: true, previousValue: 0.2))
        #expect(level.initialValue == 0.2)
        #expect(level.displayValue == 0.15)
        #expect(!level.muted)
    }
}
