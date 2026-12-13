import Foundation

public enum DisplaySelection {
    public static func isValid(_ value: String) -> Bool {
        if ["main", "all", "built-in"].contains(value) { return true }
        guard value.hasPrefix("display:") else { return false }
        return UUID(uuidString: String(value.dropFirst(8))) != nil
    }

    /// A disconnected selection stays saved; the main screen is a temporary fallback.
    public static func selectedIDs(mode: String, available: [String], builtIn: Set<String>) -> [String] {
        switch mode {
        case "all": return available
        case "built-in":
            return available.first(where: builtIn.contains).map { [$0] } ?? Array(available.prefix(1))
        default:
            if available.contains(mode) { return [mode] }
            return Array(available.prefix(1))
        }
    }
}
