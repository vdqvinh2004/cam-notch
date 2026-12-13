import Foundation
import Testing
@testable import CamNotch

@Test @MainActor func weatherStartsDisconnectedAndStopClearsState() {
    let defaults = UserDefaults(suiteName: "WeatherProviderTests.\(UUID())")!
    let provider = WeatherProvider(defaults: defaults)
    #expect(provider.status == .disconnected)
    #expect(provider.forecast == nil)
    #expect(!provider.enabled)
    provider.stop()
    #expect(provider.status == .disconnected)
    #expect(provider.error == nil)
}

@Test @MainActor func weatherChoicePersistsWithoutRequestingLocation() {
    let suite = "WeatherProviderTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    // Off: restoring and refreshing do nothing, so no location prompt can appear.
    let off = WeatherProvider(defaults: defaults)
    off.restoreIfAuthorized()
    off.refresh()
    #expect(off.status == .disconnected)
    defaults.set(true, forKey: "weather.enabled")
    #expect(WeatherProvider(defaults: defaults).enabled)
    let on = WeatherProvider(defaults: defaults)
    on.disconnect()
    #expect(!on.enabled)
    #expect(defaults.bool(forKey: "weather.enabled") == false)
    #expect(on.status == .disconnected && on.forecast == nil)
}
