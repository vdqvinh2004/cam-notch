import AppKit
import SwiftUI
import CamNotchCore

@main
private enum ConnectivityAnimationProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw NSError(domain: "probe.arguments", code: 1) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let device = ConnectedPeripheral(id: "synthetic", name: "Test headphones",
                                         battery: PeripheralBattery(values: ["left": 85, "right": 70, "case": 55]),
                                         appearance: .headphones)
        func notice(_ device: ConnectedPeripheral, connected: Bool) throws -> Notice {
            var state = NoticeState()
            state.show(title: "Connection fixture", message: "", now: Date(), duration: 5,
                       connection: ConnectivityChange(device: device, connected: connected))
            guard let result = state.current else { throw NSError(domain: "probe.notice", code: 1) }
            return result
        }
        let host = NSHostingView(rootView: NoticeView(notice: try notice(device, connected: true))
            .frame(width: 338, height: 64).background(.black).preferredColorScheme(.dark))
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 338, height: 64),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        func sample(_ name: String) throws -> [UInt8] {
            host.layoutSubtreeIfNeeded()
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw NSError(domain: "probe.bitmap", code: 1)
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw NSError(domain: "probe.png", code: 1)
            }
            try png.write(to: output.appendingPathComponent(name + ".png"))
            var pixels: [UInt8] = []
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    let red = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.redComponent ?? 0
                    pixels.append(UInt8(max(0, min(255, (red * 255).rounded()))))
                }
            }
            return pixels
        }
        let initial = try sample("connected-initial")
        RunLoop.main.run(until: Date().addingTimeInterval(0.19))
        let intermediate = try sample("connected-intermediate")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let settled = try sample("connected-settled")
        let firstDifference = zip(initial, intermediate).filter { abs(Int($0) - Int($1)) > 10 }.count
        let secondDifference = zip(intermediate, settled).filter { abs(Int($0) - Int($1)) > 10 }.count
        host.rootView = NoticeView(notice: try notice(device, connected: false))
            .frame(width: 338, height: 64).background(.black).preferredColorScheme(.dark)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        _ = try sample("disconnected-settled")
        let generic = ConnectedPeripheral(id: "generic", name: "A very long generic Bluetooth device name without model identification")
        host.rootView = NoticeView(notice: try notice(generic, connected: true))
            .frame(width: 338, height: 64).background(.black).preferredColorScheme(.dark)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        _ = try sample("generic-unknown-battery")
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let result: [String: Any] = ["hardwareTouched": false, "productionView": true,
            "reduceMotion": reduced, "initialToIntermediateChangedPixels": firstDifference,
            "intermediateToSettledChangedPixels": secondDifference]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("result.json"))
        if !reduced { precondition(firstDifference > 20 && secondDifference > 20, "Expected distinct motion samples") }
        print("PASS: synthetic production connectivity view; no providers started. Reduce Motion: \(reduced)")
    }
}
