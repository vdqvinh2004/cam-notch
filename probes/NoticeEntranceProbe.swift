import AppKit
import SwiftUI
import CamNotchCore

// Finite offscreen animation sampling of the production view, never a device-volume fixture.
@main
private enum NoticeEntranceProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw NSError(domain: "NoticeEntranceProbe.argument", code: 2) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var state = NoticeState()
        state.show(title: "Volume", message: "", now: Date(), duration: 5,
                   level: NoticeLevel(kind: .volume, value: 0.25, previousValue: 0.75))
        guard let notice = state.current else { throw NSError(domain: "NoticeEntranceProbe.notice", code: 2) }
        let root = NoticeView(notice: notice).frame(width: 338, height: 64).background(.black).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 338, height: 64), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func sample(_ name: String) throws -> Int {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw NSError(domain: "NoticeEntranceProbe.bitmap", code: 2) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "NoticeEntranceProbe.png", code: 2) }
            try png.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
            let scale = Double(bitmap.pixelsWide) / 338
            let y = bitmap.pixelsHigh / 2
            return (Int(58 * scale)..<Int(270 * scale)).filter { x in
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return min(color.redComponent, color.greenComponent, color.blueComponent) > 0.8
            }.count
        }
        let initial = try sample("initial-previous-level")
        RunLoop.main.run(until: Date().addingTimeInterval(0.27))
        let intermediate = try sample("intermediate")
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let settled = try sample("settled-new-level")
        let result: [String: Any] = ["syntheticPrevious": 0.75, "syntheticTarget": 0.25,
                                    "initialBrightPixels": initial, "intermediateBrightPixels": intermediate,
                                    "settledBrightPixels": settled, "hardwareTouched": false]
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
        guard initial > intermediate, intermediate > settled, settled > 0 else { Foundation.exit(1) }
    }
}
