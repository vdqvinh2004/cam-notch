import AppKit
import ApplicationServices

/// The one Accessibility grant behind FaceTime's call time, exact full-screen detection and key replacement. macOS does
/// not announce it changing, so callers check it when they need it.
enum AccessibilityAccess {
    static var granted: Bool { AXIsProcessTrusted() }

    @MainActor private static var prompted = false
    /// The system prompt first; macOS shows it once, so asking again opens Privacy & Security › Accessibility instead.
    @MainActor static func request() {
        guard !granted else { return }
        if !prompted {
            prompted = true
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Whether the window of `pid` at `bounds` (Core Graphics coordinates) is in full screen, as the app says; nil without
    /// access or when no window of the app is at those bounds.
    static func isFullScreen(pid: pid_t, bounds: CGRect) -> Bool? {
        guard granted else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25) // runs on the main thread: a hung app must not stall the notch
        for window in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            var origin = CGPoint.zero, size = CGSize.zero
            guard let position = value(window, kAXPositionAttribute), let extent = value(window, kAXSizeAttribute),
                  AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size),
                  abs(origin.x - bounds.minX) <= 2, abs(origin.y - bounds.minY) <= 2,
                  abs(size.width - bounds.width) <= 2, abs(size.height - bounds.height) <= 2 else { continue }
            return value(window, "AXFullScreen") as? Bool
        }
        return nil
    }

    static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var result: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
    }
}
