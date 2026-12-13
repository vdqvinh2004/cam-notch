import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@MainActor @Test func keepAwakeHoldsOnlyWhileLockedAndIsReleasedOnUnlockAndStop() throws {
    let suite = "lockscreen.tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(defaults: defaults, trayFile: FileManager.default.temporaryDirectory.appendingPathComponent("\(suite).json"))
    let controller = LockScreenController(model: model)
    #expect(!controller.keepingAwake)

    model.lockScreen.keepAwake = true
    controller.update()
    #expect(!controller.keepingAwake) // unlocked: nothing held

    model.screenLockChanged(true)
    controller.update()
    #expect(controller.keepingAwake)

    model.screenLockChanged(false)
    controller.update()
    #expect(!controller.keepingAwake)

    model.screenLockChanged(true)
    controller.update()
    #expect(controller.keepingAwake)
    controller.stop()
    #expect(!controller.keepingAwake)
    #expect(LockScreenPreferences.decode(defaults.data(forKey: "lockscreen.v1")).keepAwake) // saved
}
