import AppKit
import ApplicationServices
import CamNotchCore

/// What FaceTime shows about its call, read from the call item it publishes for the Touch Bar (macOS has no call API to
/// ask). The item is there on every Mac, Touch Bar or not: `AXFunctionRowTopLevelElements` › static texts such as the
/// other party and "FaceTime Video 00:17" (seen on macOS 27). Video calls publish it from FaceTime; audio calls and calls
/// through the iPhone from Phone. Needs Accessibility access; without it, a call's time runs from when the microphone
/// was taken and its kind is unknown.
enum CallClockReader {
    struct Reading: Equatable {
        /// The app the call is in, whose window clicking the call brings forward.
        let source: String
        let kind: CallKind?
        /// The call time shown; nil while ringing, or for a call whose item shows none (a bare button).
        let elapsed: TimeInterval?
        /// Placed but not answered: the item names the call but shows no time yet.
        var ringing = false
    }

    /// The apps whose call item is read for a call held by `app`.
    static func sources(for app: String) -> [String] {
        app == "com.apple.FaceTime" ? ["com.apple.FaceTime", "com.apple.mobilephone"] : []
    }

    /// The first app showing a call item; nil without access or when none does.
    nonisolated static func read(for app: String) -> Reading? {
        guard AccessibilityAccess.granted else { return nil }
        for bundle in sources(for: app) {
            for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundle) {
                let element = AXUIElementCreateApplication(running.processIdentifier)
                AXUIElementSetMessagingTimeout(element, 0.5) // a busy app must not hold the read
                guard let items = AccessibilityAccess.value(element, "AXFunctionRowTopLevelElements") as? [AXUIElement],
                      !items.isEmpty else { continue }
                var texts: [String] = [], budget = 200
                for item in items { collect(item, depth: 0, budget: &budget, into: &texts) }
                let elapsed = texts.lazy.compactMap(CallClock.elapsed(in:)).first
                return Reading(source: bundle, kind: CallKind(source: bundle, texts: texts), elapsed: elapsed,
                               ringing: elapsed == nil && !texts.isEmpty)
            }
        }
        return nil
    }

    private static func collect(_ element: AXUIElement, depth: Int, budget: inout Int, into texts: inout [String]) {
        budget -= 1
        guard budget > 0 else { return }
        if AccessibilityAccess.value(element, kAXRoleAttribute) as? String == kAXStaticTextRole,
           let text = AccessibilityAccess.value(element, kAXValueAttribute) as? String, !text.isEmpty { texts.append(text) }
        guard depth < 5, let children = AccessibilityAccess.value(element, kAXChildrenAttribute) as? [AXUIElement] else { return }
        for child in children { collect(child, depth: depth + 1, budget: &budget, into: &texts) }
    }
}
