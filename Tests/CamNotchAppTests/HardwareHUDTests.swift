import Testing
@testable import CamNotch

@Test @MainActor func hardwareHUDStartsAndStopsWithoutTapOrHardwareActions() {
    let hud = HardwareHUDController()
    var actions = 0
    hud.perform = { _, _ in actions += 1; return .handled }
    #expect(!hud.enabled)
    hud.stop()
    #expect(!hud.enabled)
    #expect(actions == 0)
    #expect(hud.status == "Off — system keys unchanged")
}
