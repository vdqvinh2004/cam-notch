import AppKit
import Foundation
import CamNotchCore

// Attended, explicitly approved two-percentage-point adjustment with one restoration attempt.
@main
private enum HardwareWriteProbe {
    struct Result: Codable {
        var component: String
        var initial: Double
        var target: Double
        var adjusted: Double?
        var restored: Double?
        var adjustmentConfirmed = false
        var restorationConfirmed = false
        var providerReportedError = false
    }

    static func target(_ initial: Double) -> Double {
        initial >= 0.04 ? initial - 0.02 : initial + 0.02
    }

    @MainActor static func main() throws {
        if CommandLine.arguments.dropFirst().elementsEqual(["--self-test"]) {
            for initial in [0.0, 0.01, 0.04, 0.5, 1.0] {
                let next = target(initial)
                precondition(next >= 0 && next <= 1)
                precondition(abs(abs(next - initial) - 0.02) < 0.000001)
            }
            print("PASS: bounded target self-check; no providers created or hardware touched")
            return
        }
        guard CommandLine.arguments.dropFirst().elementsEqual(["--attended-two-percent-and-restore"]) else {
            throw NSError(domain: "CamNotch.HardwareProbe", code: 2)
        }
        let brightness = BrightnessProvider()
        let audio = AudioProvider()
        defer { brightness.stop(); audio.stop() }
        brightness.refresh()
        audio.refresh()
        guard let initialBrightness = brightness.value, brightness.writable,
              let display = DisplayChoice.current().first(where: \.builtIn)?.id,
              let initialVolume = audio.state.volume, audio.state.canSetVolume,
              let output = audio.state.output, let muted = audio.state.muted else {
            print("PRECONDITION FAILED: no hardware writes; both providers must expose supported values")
            Foundation.exit(2)
        }
        var records: [Result] = []
        var light = Result(component: "built-in-brightness", initial: initialBrightness, target: target(initialBrightness))
        brightness.setValue(light.target)
        light.providerReportedError = brightness.error != nil
        light.adjusted = brightness.value
        light.adjustmentConfirmed = brightness.value.map { abs($0 - light.target) <= 0.005 } ?? false
        if DisplayChoice.current().first(where: \.builtIn)?.id == display {
            brightness.setValue(initialBrightness)
            light.providerReportedError = light.providerReportedError || brightness.error != nil
            light.restored = brightness.value
            light.restorationConfirmed = brightness.value.map { abs($0 - initialBrightness) <= 0.005 } ?? false
        }
        records.append(light)
        if light.adjustmentConfirmed && light.restorationConfirmed && !light.providerReportedError {
            audio.refresh()
            if audio.state.output == output, audio.state.muted == muted,
               let current = audio.state.volume, abs(current - initialVolume) <= 0.001 {
                var sound = Result(component: "current-output-volume", initial: Double(initialVolume), target: target(Double(initialVolume)))
                audio.setVolume(sound.target)
                sound.providerReportedError = audio.error != nil
                sound.adjusted = audio.state.volume.map(Double.init)
                sound.adjustmentConfirmed = sound.adjusted.map { abs($0 - sound.target) <= 0.005 } ?? false
                if audio.state.output == output, audio.state.muted == muted {
                    audio.setVolume(Double(initialVolume))
                    sound.providerReportedError = sound.providerReportedError || audio.error != nil
                    sound.restored = audio.state.volume.map(Double.init)
                    sound.restorationConfirmed = sound.restored.map { abs($0 - Double(initialVolume)) <= 0.005 } ?? false
                }
                records.append(sound)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(records), as: UTF8.self))
        guard records.count == 2, records.allSatisfy({ $0.adjustmentConfirmed && $0.restorationConfirmed && !$0.providerReportedError }) else {
            Foundation.exit(1)
        }
    }
}
