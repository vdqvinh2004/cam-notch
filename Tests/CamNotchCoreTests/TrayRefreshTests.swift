import Foundation
import Testing
@testable import CamNotchCore

@Test func trayRefreshUpdatesReferenceNameWithoutChangingOriginal() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let original = root.appendingPathComponent("original.txt")
    let bytes = Data("fixture unchanged".utf8)
    try bytes.write(to: original)
    let bookmark = try original.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
    let item = TrayItem(id: UUID(), name: "old name", bookmark: bookmark)
    let file = root.appendingPathComponent("tray.json")
    try JSONEncoder().encode([item]).write(to: file)
    var store = try TrayStore(file: file)
    let url = try store.refresh(id: item.id)
    #expect(url.standardizedFileURL == original.standardizedFileURL)
    #expect(store.items.first?.id == item.id)
    #expect(store.items.first?.name == "original.txt")
    #expect(try Data(contentsOf: original) == bytes)
    #expect(try TrayStore(file: file).items == store.items)
    try FileManager.default.removeItem(at: original)
    let saved = try Data(contentsOf: file)
    #expect(throws: (any Error).self) { try store.refresh(id: item.id) }
    #expect(try Data(contentsOf: file) == saved)
}
