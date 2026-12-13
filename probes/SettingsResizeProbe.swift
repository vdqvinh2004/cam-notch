import ApplicationServices
import Foundation

// Read-only: reports whether each window's AXSize/AXPosition are settable, plus current values.
// Usage: swift probes/SettingsResizeProbe.swift <pid>

guard CommandLine.arguments.count == 2, let pid = pid_t(CommandLine.arguments[1]) else {
    fputs("usage: SettingsResizeProbe <pid>\n", stderr); exit(2)
}
let app = AXUIElementCreateApplication(pid)
var list: CFArray?
var err = AXUIElementCopyAttributeNames(app, &list)
guard err == .success, let names = list as? [String] else {
    print("AX error \(err.rawValue) reading attribute names"); exit(1)
}
var windowsRef: CFTypeRef?
err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef)
guard err == .success, let windows = windowsRef as? [AXUIElement] else {
    print("AX error \(err.rawValue) reading windows"); exit(1)
}
for (index, window) in windows.enumerated() {
    var titleRef: CFTypeRef?
    _ = AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleRef)
    var sizeRef: CFTypeRef?
    _ = AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef)
    var posRef: CFTypeRef?
    _ = AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef)
    var sizeSettable = DarwinBoolean(false)
    let sizeSettableErr = AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &sizeSettable)
    var posSettable = DarwinBoolean(false)
    _ = AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &posSettable)
    func point(_ value: CFTypeRef?) -> String {
        guard let value else { return "nil" }
        var pt = CGPoint.zero
        guard AXValueGetValue(value as! AXValue, .cgPoint, &pt) else { return "non-point" }
        return "(\(pt.x), \(pt.y))"
    }
    var sizeOut = CGSize.zero
    if let value = sizeRef, CFGetTypeID(value) == AXValueGetTypeID() {
        _ = AXValueGetValue(value as! AXValue, .cgSize, &sizeOut)
    }
    print("window[\(index)] title=\(titleRef as? String ?? "?") size=\(Int(sizeOut.width))x\(Int(sizeOut.height)) pos=\(point(posRef)) sizeSettable=\(sizeSettable.boolValue) (\(sizeSettableErr.rawValue)) posSettable=\(posSettable.boolValue)")
}
print("AX attributes available: \(names.count)")
