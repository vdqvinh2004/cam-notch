import Foundation

public enum VolumeScalar {
    public static func validated(_ value: Double) -> Float32? {
        guard value.isFinite, (0...1).contains(value) else { return nil }
        return Float32(value)
    }

    // A nil channel is known silence, never missing calibration; hardware mappings supply the dB values.
    public static func decibelTargets(_ levels: [Float32?], reference: Int, target: Float32,
                                      ranges: [ClosedRange<Float32>]) -> [Float32?]? {
        guard !levels.isEmpty, levels.count <= 32, levels.count == ranges.count,
              levels.indices.contains(reference), let baseline = levels[reference],
              baseline.isFinite, target.isFinite else { return nil }
        var result: [Float32?] = []
        for (level, range) in zip(levels, ranges) {
            guard range.lowerBound.isFinite, range.upperBound.isFinite else { return nil }
            guard let level else { result.append(nil); continue }
            let value = target + (level - baseline)
            guard level.isFinite, range.contains(level), value.isFinite, range.contains(value) else { return nil }
            result.append(value)
        }
        return result
    }

    public static func percentage(_ value: Float32?) -> Int? {
        guard let value, value.isFinite, (0...1).contains(value) else { return nil }
        return Int((value * 100).rounded())
    }
}
