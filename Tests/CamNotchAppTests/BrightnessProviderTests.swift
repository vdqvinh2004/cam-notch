import Testing
@testable import CamNotch

@Test @MainActor func brightnessDoesNotLoadOrWriteBeforeExplicitRead() {
    let provider = BrightnessProvider()
    #expect(provider.value == nil)
    #expect(!provider.writable)
    for value in [Double.nan, .infinity, -1, 2, 0.5] { provider.setValue(value) }
    #expect(provider.value == nil)
    #expect(!provider.writable)
    #expect(provider.error == nil)
    provider.stop()
    #expect(provider.value == nil)
}

@Test @MainActor func brightnessObservationEstablishesBaselineAndStopsCleanly() async throws {
    let provider = BrightnessProvider()
    var changes = 0
    provider.changed = { _, _ in changes += 1 }
    provider.start() // Read-only baseline; no setter, permission request or event tap.
    #expect(changes == 0)
    provider.stop()
    try await Task.sleep(for: .milliseconds(140))
    #expect(changes == 0)
    #expect(provider.value == nil)
    #expect(!provider.writable)
}
