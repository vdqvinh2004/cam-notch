import CoreGraphics

/// Whether a full-screen app fills a display, read from the on-screen window list (bounds and layers only, which need no
/// Screen Recording permission). Leaving the panel out of full-screen Spaces through its collection behaviour is not
/// enough: a `.canJoinAllSpaces` panel at status-bar level still shows over a full-screen video.
public enum FullScreenDetection {
    public struct Window: Sendable {
        public let layer: Int
        public let ownerPID: Int32
        /// Core Graphics coordinates: origin at the top left of the main display.
        public let bounds: CGRect
        public init(layer: Int, ownerPID: Int32, bounds: CGRect) {
            self.layer = layer
            self.ownerPID = ownerPID
            self.bounds = bounds
        }
    }

    /// True when another app's normal window spans `screen` from the camera housing down and no menu bar shows across its
    /// top, as in a full-screen Space (macOS keeps a full-screen window below the housing on a notched display).
    /// `isFullScreen` is the app's own answer for such a window (Accessibility's `AXFullScreen`) and wins over the bounds:
    /// true is full screen even though macOS 27 keeps its menu bar window listed there; false is a window merely zoomed
    /// under a hidden menu bar; nil (no access, or a borderless player or slideshow) leaves it to the bounds.
    public static func fills(_ screen: CGRect, windows: [Window], ownPID: Int32, menuBarLayer: Int, housing: CGFloat,
                             isFullScreen: (Window) -> Bool? = { _ in nil }) -> Bool {
        var covered = false, menuBar = false
        for window in windows where window.bounds.intersects(screen) {
            if window.layer == menuBarLayer, window.bounds.minY <= screen.minY + 1 { menuBar = true }
            guard window.layer == 0, window.ownerPID != ownPID, window.bounds.width >= screen.width - 1,
                  window.bounds.minY <= screen.minY + housing + 1, window.bounds.maxY >= screen.maxY - 1 else { continue }
            switch isFullScreen(window) {
            case true?: return true
            case false?: continue
            case nil:
                // AppKit parks a full-screen window's title bar above the display, out of view (seen as YouTube at
                // y −75 on macOS 27): that tells full screen without Accessibility, since the menu bar stays listed.
                if windows.contains(where: { $0.ownerPID == window.ownerPID && $0.layer == 0 && $0.bounds.maxY <= screen.minY + 1
                    && $0.bounds.minX < screen.maxX && $0.bounds.maxX > screen.minX && $0.bounds.width >= screen.width - 1 }) { return true }
                covered = true
            }
        }
        return covered && !menuBar
    }

    /// Mission Control (and App Exposé) is a Dock window over the whole display at the Dock's layer; the Dock itself
    /// never covers the display (seen on macOS 27).
    public static func missionControl(on screen: CGRect, windows: [Window], dockPID: Int32, dockLayer: Int) -> Bool {
        windows.contains { $0.ownerPID == dockPID && $0.layer == dockLayer && $0.bounds.contains(screen) }
    }

    /// Another app's window above `level` under `point`: the pointer is on that window, not on anything below it (seen
    /// on macOS 27: the ⌘⇧5 screenshot overlay covers the display at layer 1498).
    public static func covers(_ point: CGPoint, windows: [Window], ownPID: Int32, above level: Int) -> Bool {
        windows.contains { $0.ownerPID != ownPID && $0.layer > level && $0.bounds.contains(point) }
    }
}
