import Foundation
import Testing
@testable import CamNotchCore

private func tone(frequency: Double, amplitude: Double = 0.5, offset: Double = 0, sampleRate: Double = 48_000) -> [Float] {
    (0..<WaveformAnalyzer.frameCount).map { index in
        Float(offset + amplitude * sin(2 * .pi * frequency * Double(index) / sampleRate))
    }
}

@Test func spectrumSilenceAndConstantBiasAreNotFakeActivity() throws {
    let analyzer = try #require(WaveformAnalyzer())
    for constant: Float in [0, 3] {
        let frame = try #require(analyzer.analyze(Array(repeating: constant, count: 1024), sampleRate: 48_000))
        #expect(frame.levels.count == 16)
        #expect(frame.levels.allSatisfy { $0 == 0 })
        #expect(frame.peak == 0)
        #expect(frame.rms == 0)
        #expect(frame.dominantFrequency == nil)
    }
}

@Test func spectrumFindsKnownSyntheticToneAndRMS() throws {
    let analyzer = try #require(WaveformAnalyzer())
    let frame = try #require(analyzer.analyze(tone(frequency: 1000), sampleRate: 48_000))
    let frequency = try #require(frame.dominantFrequency)
    #expect(abs(frequency - 1000) <= 48_000.0 / 1024)
    #expect(abs(Double(frame.rms) - 0.5 / sqrt(2)) < 0.02)
    #expect(abs(frame.peak - 0.5) < 0.02)
    #expect(frame.levels.allSatisfy { $0.isFinite && (0...1).contains($0) })
    #expect((frame.levels.max() ?? 0) > 0.8)
}

@Test func spectrumRemovesDCWithoutChangingTone() throws {
    let analyzer = try #require(WaveformAnalyzer())
    let plain = try #require(analyzer.analyze(tone(frequency: 1000), sampleRate: 48_000))
    let biased = try #require(analyzer.analyze(tone(frequency: 1000, offset: 3), sampleRate: 48_000))
    #expect(plain.dominantFrequency == biased.dominantFrequency)
    #expect(abs(plain.rms - biased.rms) < 0.001)
}

@Test func spectrumFindsStrongerOfTwoTones() throws {
    let analyzer = try #require(WaveformAnalyzer())
    let low = tone(frequency: 250, amplitude: 0.2)
    let high = tone(frequency: 4000, amplitude: 0.7)
    let samples = zip(low, high).map { $0 + $1 }
    let frame = try #require(analyzer.analyze(samples, sampleRate: 48_000))
    let frequency = try #require(frame.dominantFrequency)
    #expect(abs(frequency - 4000) <= 48_000.0 / 1024)
}

@Test(arguments: [0, 1, 511, 1023, 2048])
func spectrumRejectsWrongFrameCount(_ count: Int) throws {
    let analyzer = try #require(WaveformAnalyzer())
    #expect(analyzer.analyze(Array(repeating: 0, count: count), sampleRate: 48_000) == nil)
}

@Test(arguments: [0.0, -48_000.0, Double.nan, Double.infinity, 384_001])
func spectrumRejectsInvalidSampleRate(_ rate: Double) throws {
    let analyzer = try #require(WaveformAnalyzer())
    #expect(analyzer.analyze(Array(repeating: 0, count: 1024), sampleRate: rate) == nil)
}

@Test func spectrumRejectsNonfiniteSamplesAndBoundsDisplay() throws {
    let analyzer = try #require(WaveformAnalyzer())
    for invalid: Float in [.nan, .infinity, -.infinity, 17] {
        var samples = [Float](repeating: 0, count: 1024)
        samples[5] = invalid
        #expect(analyzer.analyze(samples, sampleRate: 48_000) == nil)
    }
    let frame = try #require(analyzer.analyze(tone(frequency: 1000, amplitude: 2), sampleRate: 48_000))
    #expect(frame.peak == 1)
    #expect(frame.rms == 1)
    #expect(frame.levels.allSatisfy { (0...1).contains($0) })
}

@Test(arguments: [8_000.0, 44_100, 48_000, 96_000, 192_000, 384_000])
func spectrumSupportsDeclaredSampleRates(_ rate: Double) throws {
    let analyzer = try #require(WaveformAnalyzer())
    let frame = try #require(analyzer.analyze(tone(frequency: 1000, sampleRate: rate), sampleRate: rate))
    let frequency = try #require(frame.dominantFrequency)
    #expect(abs(frequency - 1000) <= rate / 1024)
    #expect(frame.levels.allSatisfy { $0.isFinite && (0...1).contains($0) })
}
