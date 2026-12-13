import AppKit
import SwiftUI
import CamNotchCore

@main
private enum NoticeVisualProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw NSError(domain: "NoticeVisualProbe", code: 2) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fixtures: [(label: String, kind: NoticeLevel.Kind, value: Double, muted: Bool)] = [
            ("Empty · synthetic 0%", .volume, 0, false),
            ("Midpoint · synthetic 50%", .volume, 0.5, false),
            ("Full · synthetic 100%", .volume, 1, false),
            ("Muted · synthetic 50% stored", .volume, 0.5, true),
            ("Brightness · synthetic 75%", .brightness, 0.75, false),
            ("Low battery · synthetic 15%", .battery, 0.15, false)
        ]
        let notices = fixtures.map { fixture -> Notice in
            var state = NoticeState()
            state.show(title: "Volume", message: "", now: Date(), duration: 10,
                       level: NoticeLevel(kind: fixture.kind, value: fixture.value, muted: fixture.muted))
            return state.current!
        }
        let root = VStack(alignment: .leading, spacing: 12) {
            Text("HUD visual fixtures — not live device state").font(.headline)
            ForEach(Array(fixtures.enumerated()), id: \.offset) { index, fixture in
                VStack(alignment: .leading, spacing: 3) {
                    Text(fixture.label).font(.caption).foregroundStyle(.secondary)
                    NoticeView(notice: notices[index])
                        .frame(width: 338, height: 64)
                        .background(.black, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .padding(20)
        .frame(width: 390, height: 660)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(.dark)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 390, height: 660), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw NSError(domain: "NoticeVisualProbe.render", code: 2) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "NoticeVisualProbe.png", code: 2) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        print("Rendered production NoticeView with isolated synthetic levels; no hardware or permissions used")
    }
}
