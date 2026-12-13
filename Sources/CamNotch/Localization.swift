import CamKit
import Foundation

/// CamNotch text in the current language (CamKit's one switch). Keys are the English text; Vietnamese values are in
/// Resources/Localizable.xcstrings.
func tr(_ key: String) -> String { CamLanguage.text(key, bundle: .module) }

/// Text with placeholders (`%@`, `%lld`) filled in the current language's order.
func trf(_ key: String, _ arguments: CVarArg...) -> String { String(format: tr(key), arguments: arguments) }

extension CamAppIdentity {
    // Never change after the first release: installed copies update through it (cam-kit DESIGN.md, rule 3).
    static let camNotch = CamAppIdentity(name: "CamNotch", bundleName: "CamNotch.app", bundleIdentifier: "local.camnotch.app",
                                         repository: "vdqvinh2004/cam-notch", assetPrefix: "CamNotch", folderName: "cam-notch")
}
