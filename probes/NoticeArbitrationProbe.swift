import AppKit
import SwiftUI
import CamNotchCore
@testable import CamNotch

/// Offscreen production NotchView; isolated defaults/tray, no provider startup or hardware access.
@main
private enum NoticeArbitrationProbe {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw NSError(domain: "probe.arguments", code: 1) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let suite = "CamNotchProbe.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let model = AppModel(defaults: defaults, trayFile: temporary.appendingPathComponent("tray.json"))
        model.preferences.translucent = false
        let presentation = PanelPresentation()
        presentation.expand(tab: .files)
        let host = NSHostingView(rootView: NotchView(model: model, presentation: presentation, gap: 208, topHeight: 38))
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 620, height: 402),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        let now = Date()
        func capture(_ name: String, height: CGFloat) throws {
            window.setContentSize(NSSize(width: 620, height: height))
            host.layoutSubtreeIfNeeded()
            // Allow SwiftUI observation/layout to commit between synthetic states.
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw NSError(domain: "probe.bitmap", code: 1)
            }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else {
                throw NSError(domain: "probe.png", code: 1)
            }
            try png.write(to: output.appendingPathComponent(name + ".png"))
        }
        _ = model.notices.show(title: "Volume", message: "", now: now, duration: 10,
                                level: NoticeLevel(kind: .volume, value: 0.5))
        try capture("expanded-volume", height: 402)
        _ = model.notices.show(title: "Timer finished", message: "Synthetic completion", now: now, duration: 2, kind: .timer)
        _ = model.notices.show(title: "Brightness", message: "", now: now, duration: 5,
                                level: NoticeLevel(kind: .brightness, value: 0.75))
        precondition(model.notices.current?.kind == .timer)
        try capture("expanded-timer", height: 402)
        model.notices.expire(at: now.addingTimeInterval(2))
        precondition(model.notices.current?.kind == .brightness)
        try capture("expanded-resumed-brightness", height: 402)
        model.notices.expire(at: now.addingTimeInterval(10))
        precondition(model.notices.current == nil && presentation.tab == .files && presentation.expanded && presentation.pinned)
        try capture("expanded-restored-files", height: 338)
        presentation.stop()
        print("PASS: offscreen production NotchView, 4 synthetic states, Files selection preserved; no hardware/providers started")
    }
}
