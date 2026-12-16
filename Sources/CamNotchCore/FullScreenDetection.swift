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
    /// shortcut: bounds, not the private Space type; a zoomed window with the menu bar set to always hide also counts.
    public static func fills(_ screen: CGRect, windows: [Window], ownPID: Int32, menuBarLayer: Int, housing: CGFloat) -> Bool {
        var covered = false
        for window in windows where window.bounds.intersects(screen) {
            if window.layer == menuBarLayer, window.bounds.minY <= screen.minY + 1 { return false }
            if window.layer == 0, window.ownerPID != ownPID, window.bounds.width >= screen.width - 1,
               window.bounds.minY <= screen.minY + housing + 1, window.bounds.maxY >= screen.maxY - 1 {
                covered = true
            }
        }
        return covered
    }
}
