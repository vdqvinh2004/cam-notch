import AppKit
import QuartzCore
import CamNotchCore
@testable import CamNotch

// Visual fixture: the real panel and motion driver, isolated defaults, no provider startup.
@main
private enum IslandMotionProbe {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        guard let screen = NSScreen.main, CommandLine.arguments.count == 2 else { throw CocoaError(.fileNoSuchFile) }
        let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let suite = "CamNotch.Motion.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let model = AppModel(defaults: defaults, trayFile: scratch.appendingPathComponent("tray.json"))
        model.preferences.expandOnHover = false // Exercise the hover callbacks explicitly without moving the user's pointer.
        let controller = NotchPanelController(screen: screen, model: model)
        defer { controller.stop() }
        var rows = ["phase,time_ms,width,height,visible"]
        let start = CACurrentMediaTime()
        func sample(_ phase: String, for seconds: Double) {
            let end = CACurrentMediaTime() + seconds
            while CACurrentMediaTime() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 100))
                // The island animates inside its window; the window is resized only when a motion starts and settles.
                let size = controller.presentation.silhouette
                rows.append("\(phase),\(Int((CACurrentMediaTime() - start) * 1000)),\(size.width),\(size.height),\(controller.panel.isVisible)")
            }
        }
        func capture(_ name: String) throws {
            guard let host = controller.panel.contentView, let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileReadUnknown) }
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
        }
        model.countdown = Countdown(phase: .running(deadline: Date().addingTimeInterval(222)), duration: 240)
        sample("appear", for: 0.55); try capture("compact")
        controller.presentation.hover(true, enabled: true, tab: .timer)
        sample("hover", for: 0.15); try capture("hover")
        sample("expand", for: 0.65); try capture("expanded")
        controller.presentation.hover(false, enabled: true, tab: nil)
        sample("leave", for: 0.28)
        controller.presentation.hover(true, enabled: true, tab: .timer)
        sample("reverse", for: 0.68)
        controller.presentation.dismiss(in: model)
        sample("hide", for: 0.65)
        try rows.joined(separator: "\n").write(to: out.appendingPathComponent("frames.csv"), atomically: true, encoding: .utf8)
        print("Visual sample complete; Reduce Motion: \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
    }
}
