import Testing
@testable import CamNotchCore

@Test func invalidDirectDecibelsNeverBecomeBalancedTargets() {
    let corrupt: Float32 = 3.455832023404375e30
    let ranges: [ClosedRange<Float32>] = [-100...0, -100...0]
    #expect(VolumeScalar.decibelTargets([corrupt, corrupt], reference: 0, target: -55.562496, ranges: ranges) == nil)
    let mapped: [Float32?] = [-53.999996, -53.999996]
    let targets = VolumeScalar.decibelTargets(mapped, reference: 0, target: -55.562496, ranges: ranges)
    #expect(targets == [-55.562496, -55.562496])
    #expect(VolumeScalar.decibelTargets([-54, -60], reference: 0, target: -55.5, ranges: ranges) == [-55.5, -61.5])
}
