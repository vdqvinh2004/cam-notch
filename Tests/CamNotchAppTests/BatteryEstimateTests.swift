import Foundation
import Testing
@testable import CamNotch

@Test func batteryEstimateRejectsUnknownAndExternalPower() {
    #expect(BatterySnapshot.validatedRemaining(-1, onAC: false) == nil)
    #expect(BatterySnapshot.validatedRemaining(-2, onAC: false) == nil)
    #expect(BatterySnapshot.validatedRemaining(.nan, onAC: false) == nil)
    #expect(BatterySnapshot.validatedRemaining(.infinity, onAC: false) == nil)
    #expect(BatterySnapshot.validatedRemaining(3_600, onAC: true) == nil)
    #expect(BatterySnapshot.validatedRemaining(3_600, onAC: false) == 3_600)
}
