import AppKit
import CamNotchCore

struct DisplayChoice: Identifiable {
    let id: String
    let name: String
    let screen: NSScreen
    let builtIn: Bool

    @MainActor static func current() -> [DisplayChoice] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
            let id = "display:\(CFUUIDCreateString(nil, uuid) as String)"
            return DisplayChoice(id: id, name: screen.localizedName, screen: screen, builtIn: CGDisplayIsBuiltin(number) != 0)
        }
    }

    @MainActor static func screens(mode: String) -> [NSScreen] {
        let choices = DisplayChoice.current()
        let ids = DisplaySelection.selectedIDs(mode: mode, available: choices.map(\.id), builtIn: Set(choices.filter(\.builtIn).map(\.id)))
        return ids.compactMap { id in choices.first(where: { $0.id == id })?.screen }
    }
}
