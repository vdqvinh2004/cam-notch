import AppKit
import SwiftUI
import CamNotchCore

@main enum CamNotchMain {
    @MainActor static func main() {
        migrateLegacyDefaults()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    /// Builds before 0.2 used the bundle id `dev.camnotch.CamNotch`. Copy its settings once, never overwriting a value the
    /// current app already saved; the old domain is left untouched.
    private static func migrateLegacyDefaults() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "legacyDefaultsMigrated") else { return }
        for (key, value) in defaults.persistentDomain(forName: "dev.camnotch.CamNotch") ?? [:]
        where defaults.object(forKey: key) == nil && !key.hasPrefix("NS") {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: "legacyDefaultsMigrated")
    }
}
