import Accelerate
import Foundation

public struct SpectrumFrame: Equatable, Sendable {
    public let levels: [Float]
    public let peak: Float
    public let rms: Float
    public let dominantFrequency: Double?
}

// Own on one serial executor; this non-Sendable analyzer never opens or records an audio source.
public final class WaveformAnalyzer {
    public static let frameCount = 1024
    public static let bandCount = 16
    private let setup: vDSP_DFT_Setup
    private let window: [Float]
    private let amplitudeScale: Double

    public init?() {
        guard let direction = vDSP_DFT_Direction(rawValue: 1),
              let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.frameCount), direction) else { return nil }
        self.setup = setup
        var window = [Float](repeating: 0, count: Self.frameCount)
        vDSP_hann_window(&window, vDSP_Length(window.count), Int32(vDSP_HANN_NORM))
        self.window = window
        amplitudeScale = 2 / window.reduce(0) { $0 + Double($1) }
    }

    deinit { vDSP_DFT_DestroySetup(setup) }

    public func analyze(_ samples: [Float], sampleRate: Double) -> SpectrumFrame? {
        guard samples.count == Self.frameCount, sampleRate.isFinite, (8_000...384_000).contains(sampleRate),
              samples.allSatisfy({ $0.isFinite && abs($0) <= 16 }) else { return nil }
        let mean = Float(samples.reduce(0) { $0 + Double($1) } / Double(samples.count))
        let centered = samples.map { $0 - mean }
        let peak = centered.reduce(Float(0)) { max($0, abs($1)) }
        let rms = sqrt(centered.reduce(0) { $0 + Double($1) * Double($1) } / Double(centered.count))
        var weighted = [Float](repeating: 0, count: Self.frameCount)
        vDSP_vmul(centered, 1, window, 1, &weighted, 1, vDSP_Length(Self.frameCount))
        let zero = [Float](repeating: 0, count: Self.frameCount)
        var real = zero, imaginary = zero
        vDSP_DFT_Execute(setup, weighted, zero, &real, &imaginary)
        let half = Self.frameCount / 2
        let amplitudes = (0..<half).map { hypot(Double(real[$0]), Double(imaginary[$0])) * amplitudeScale }
        let peakIndex = (1..<half).max { amplitudes[$0] < amplitudes[$1] } ?? 1
        let dominant = amplitudes[peakIndex] > 0.000_01 ? Double(peakIndex) * sampleRate / Double(Self.frameCount) : nil
        let upperFrequency = min(20_000, sampleRate / 2)
        let levels: [Float] = (0..<Self.bandCount).map { band in
            let lower = 40 * pow(upperFrequency / 40, Double(band) / Double(Self.bandCount))
            let upper = 40 * pow(upperFrequency / 40, Double(band + 1) / Double(Self.bandCount))
            let first = max(1, min(half - 1, Int((lower * Double(Self.frameCount) / sampleRate).rounded(.down))))
            let last = max(first, min(half - 1, Int((upper * Double(Self.frameCount) / sampleRate).rounded(.up))))
            let amplitude = amplitudes[first...last].max() ?? 0
            return amplitude <= 0.000_1 ? 0 : Float(min(1, max(0, (20 * log10(amplitude) + 80) / 80)))
        }
        return SpectrumFrame(levels: levels, peak: min(1, peak), rms: Float(min(1, rms)), dominantFrequency: dominant)
    }
}
