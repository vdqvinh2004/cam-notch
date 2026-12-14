import Foundation
import Testing
@testable import CamNotch

@Test @MainActor func connectivityStartsOffAndStopsWithoutPermissionOrDeviceAccess() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let provider = ConnectivityProvider(defaults: defaults)
    #expect(!provider.requested)
    #expect(provider.devices.isEmpty)
    #expect(provider.status == "Monitoring is off.")
    provider.stop()
    provider.stop()
    #expect(!provider.requested)
    #expect(provider.devices.isEmpty)
    #expect(provider.status == "Monitoring is off.")
    #expect(!provider.restoresOnLaunch)
    provider.restoreIfAuthorized() // Disabled preference must not create a manager.
    #expect(!provider.requested)
}

@Test @MainActor func connectivityShutdownPreservesOptInButExplicitDisableClearsIt() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "connectivity.monitoring.enabled")
    let provider = ConnectivityProvider(defaults: defaults)
    #expect(provider.restoresOnLaunch)
    #expect(!provider.requested) // Reading a saved preference does not itself access Bluetooth.
    provider.stop()
    let reopened = ConnectivityProvider(defaults: defaults)
    #expect(reopened.restoresOnLaunch)
    reopened.disable()
    let disabled = ConnectivityProvider(defaults: defaults)
    #expect(!disabled.restoresOnLaunch)
    #expect(!disabled.requested)
}

/// IOBluetooth reports a later connection on CoreBluetooth's queue: the handler must hand it to the main actor rather than
/// fail the actor's isolation check, which stopped the app (two crashes on 2026-12-14).
@Test @MainActor func bluetoothConnectionFromAnotherQueueDoesNotStopTheApp() async throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let provider = ConnectivityProvider(defaults: defaults)
    // Stand-ins for the notification and the device: with monitoring off, the handler reads neither, and no real
    // IOBluetooth object is made, so the test asks for no Bluetooth access.
    let selector = NSSelectorFromString("bluetoothConnected:device:")
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().async { _ = provider.perform(selector, with: NSObject(), with: NSObject()); done.resume() }
    }
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { done.resume() } } // after the hop
    #expect(provider.devices.isEmpty)
}
