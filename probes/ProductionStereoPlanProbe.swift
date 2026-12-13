import Foundation
import CamNotchCore

@main
private enum ProductionStereoPlanProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.dropFirst().elementsEqual(["--assert-fine-plan-read-only"]) else { throw NSError(domain: "StereoPlan.argument", code: 2) }
        let provider = AudioProvider()
        provider.refresh()
        defer { provider.stop() }
        guard provider.state.volumeIsStereo, let output = provider.state.output, let initial = provider.state.volume else {
            print("UNAVAILABLE: default output does not expose stereo volume")
            Foundation.exit(2)
        }
        var reports: [[String: Any]] = []
        for delta in [-1.0 / 64, 1.0 / 64] {
            let target = min(1, max(0, Double(initial) + delta))
            let plan = provider.stereoVolumePlan(target, output: output)
            reports.append(["delta": delta, "planAvailable": plan != nil,
                            "channelCount": plan?.channels.count ?? 0,
                            "targetsFinite": plan?.levels.allSatisfy { $0?.isFinite ?? true } ?? false])
        }
        print(String(decoding: try JSONSerialization.data(withJSONObject: reports, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
        guard reports.allSatisfy({ $0["planAvailable"] as? Bool == true }) else { Foundation.exit(1) }
    }
}
