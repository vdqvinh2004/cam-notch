import Foundation
import Testing

// Every tr/trf key in the app has a Vietnamese value, so the language switch never shows English (cam-kit DESIGN.md).
@Test func everyAppTextKeyHasVietnamese() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/CamNotch").standardized
    let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: sources.appendingPathComponent("Resources/Localizable.xcstrings"))) as? [String: Any]
    let strings = catalog?["strings"] as? [String: [String: Any]] ?? [:]
    let pattern = try NSRegularExpression(pattern: #"\btrf?\("((?:[^"\\]|\\.)*)""#)
    var missing: [String] = []
    for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
        let text = try String(contentsOf: file, encoding: .utf8)
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let key = String(text[Range(match.range(at: 1), in: text)!]).replacingOccurrences(of: "\\\"", with: "\"")
            let vi = ((strings[key]?["localizations"] as? [String: Any])?["vi"] as? [String: Any])?["stringUnit"] as? [String: Any]
            if (vi?["value"] as? String ?? "").isEmpty { missing.append("\(file.lastPathComponent): \(key)") }
        }
    }
    #expect(missing.isEmpty, "Missing Vietnamese: \(missing.sorted())")
}
