import Foundation
import Testing
@testable import CamNotchCore

@Test(arguments: [-0.1, 1.1, Double.nan, Double.infinity, -Double.infinity])
func invalidVolumeCannotReachDeviceSetter(_ value: Double) {
    #expect(VolumeScalar.validated(value) == nil)
}

@Test func channelPlanPreservesDecibelOffsets() {
    let plan = VolumeScalar.decibelTargets([-6, -12], reference: 0, target: -3, ranges: [-60...0, -60...0])
    #expect(plan == [-3, -9])
    let rightReference = VolumeScalar.decibelTargets([-20, -10], reference: 1, target: -15, ranges: [-60...0, -60...0])
    #expect(rightReference == [-25, -15])
}

@Test func channelPlanKeepsPannedSilentChannelSilent() {
    let plan = VolumeScalar.decibelTargets([nil, -10], reference: 1, target: -5, ranges: [-60...0, -60...0])
    #expect(plan == [nil, -5])
    #expect(VolumeScalar.decibelTargets([nil, nil], reference: 0, target: -5, ranges: [-60...0, -60...0]) == nil)
}

@Test func channelPlanRejectsClippingInsteadOfFlatteningBalance() {
    #expect(VolumeScalar.decibelTargets([-10, -5], reference: 0, target: -2, ranges: [-60...0, -60...0]) == nil)
    #expect(VolumeScalar.decibelTargets([-6, -12], reference: 0, target: -58, ranges: [-60...0, -60...0]) == nil)
}

@Test func channelPlanRejectsInvalidCalibration() {
    #expect(VolumeScalar.decibelTargets([], reference: 0, target: -5, ranges: []) == nil)
    #expect(VolumeScalar.decibelTargets([-5, -10], reference: 2, target: -5, ranges: [-60...0, -60...0]) == nil)
    #expect(VolumeScalar.decibelTargets([-5, -10], reference: 0, target: .nan, ranges: [-60...0, -60...0]) == nil)
    #expect(VolumeScalar.decibelTargets([-5, .infinity], reference: 0, target: -10, ranges: [-60...0, -60...0]) == nil)
    #expect(VolumeScalar.decibelTargets([-5, -10], reference: 0, target: -10, ranges: [-60...0]) == nil)
    #expect(VolumeScalar.decibelTargets([-5], reference: 0, target: -10, ranges: [-Float.infinity...Float.infinity]) == nil)
    #expect(VolumeScalar.decibelTargets(Array(repeating: -5, count: 33), reference: 0, target: -10,
                                        ranges: Array(repeating: -60...0, count: 33)) == nil)
}

@Test func volumeBoundsAndPercentageAreExact() {
    #expect(VolumeScalar.validated(0) == 0)
    #expect(VolumeScalar.validated(1) == 1)
    #expect(VolumeScalar.percentage(0) == 0)
    #expect(VolumeScalar.percentage(1) == 100)
    #expect(VolumeScalar.percentage(0.425) == 43)
    #expect(VolumeScalar.percentage(nil) == nil)
    #expect(VolumeScalar.percentage(.nan) == nil)
    #expect(VolumeScalar.percentage(-1) == nil)
    #expect(VolumeScalar.percentage(2) == nil)
}
