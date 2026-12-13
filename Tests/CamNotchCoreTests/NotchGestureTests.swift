import Foundation
import Testing
@testable import CamNotchCore

private func swipe(_ deltas: [(Double, Double)], inverted: Bool = true, momentum: Bool = false) -> [SwipeDirection] {
    var recognizer = SwipeRecognizer()
    var result: [SwipeDirection] = []
    for (index, delta) in deltas.enumerated() {
        if let direction = recognizer.feed(began: index == 0, ended: false, momentum: momentum,
                                           deltaX: delta.0, deltaY: delta.1, invertedFromDevice: inverted) { result.append(direction) }
    }
    _ = recognizer.feed(began: false, ended: true, momentum: false, deltaX: 0, deltaY: 0, invertedFromDevice: inverted)
    return result
}

@Test func swipeFiresOncePerGestureAfterThreshold() {
    #expect(swipe([(0, 10), (0, 10), (0, 10)]).isEmpty)                    // 30 pt: below threshold
    #expect(swipe([(0, 20), (0, 20), (0, 20), (0, 40)]) == [.down])        // one action, not one per event
    #expect(swipe([(-20, 2), (-20, 1)]) == [.left])
    #expect(swipe([(25, 25), (25, 25)]).isEmpty)                           // diagonal stays ambiguous
}

@Test func swipeFollowsFingersWhateverTheScrollingSetting() {
    #expect(swipe([(0, 40)], inverted: true) == [.down])
    #expect(swipe([(0, 40)], inverted: false) == [.up])
    #expect(swipe([(40, 0)], inverted: false) == [.left])
}

@Test func momentumWheelAndNonFiniteDeltasNeverFire() {
    #expect(swipe([(0, 80)], momentum: true).isEmpty)
    var wheel = SwipeRecognizer() // a mouse wheel has no began phase
    #expect(wheel.feed(began: false, ended: false, momentum: false, deltaX: 0, deltaY: 80, invertedFromDevice: true) == nil)
    #expect(swipe([(.nan, 80), (0, 0)]).isEmpty)
}

@Test func idleEventIsLiveFromLeadTimeUntilItEnds() {
    let start = Date(timeIntervalSince1970: 10_000)
    let end = start.addingTimeInterval(3_600)
    #expect(!LiveEvent.isLive(start: start, end: end, allDay: false, now: start.addingTimeInterval(-16 * 60), leadMinutes: 15))
    #expect(LiveEvent.isLive(start: start, end: end, allDay: false, now: start.addingTimeInterval(-15 * 60), leadMinutes: 15))
    #expect(LiveEvent.isLive(start: start, end: end, allDay: false, now: start.addingTimeInterval(600), leadMinutes: 15))
    #expect(!LiveEvent.isLive(start: start, end: end, allDay: false, now: end, leadMinutes: 15))
    #expect(!LiveEvent.isLive(start: start, end: end, allDay: true, now: start, leadMinutes: 15))
}
