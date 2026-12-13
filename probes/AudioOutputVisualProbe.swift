import AppKit
import SwiftUI
import CamNotchCore

@main
private enum AudioOutputVisualProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw NSError(domain: "probe.arguments", code: 1) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let fixtures: [(String, AudioOutputAppearance)] = [
            ("Built-in speakers", .mac), ("Wireless headphones", .headphones),
            ("External speakers", .speaker), ("Unknown output", .generic)
        ]
        let root = VStack(spacing: 12) {
            ForEach(fixtures, id: \.0) { name, appearance in
                AudioOutputNoticeView(output: AudioOutputNotice(name: name, appearance: appearance))
                    .frame(width: 338, height: 64).background(.black, in: RoundedRectangle(cornerRadius: 16))
            }
        }.padding(16).background(Color(nsColor: .windowBackgroundColor)).preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 370, height: 324),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw NSError(domain: "probe.bitmap", code: 1) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "probe.png", code: 1) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("PASS: production audio-output icon fallback fixtures; no device/provider access")
    }
}
