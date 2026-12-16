import Foundation
import Testing
@testable import CamNotchCore

@Test func geometryKeepsTopEdgeAndHandlesSecondaryDisplays() {
    let screen = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
    let frame = NotchGeometry.frame(screen: screen, size: CGSize(width: 620, height: 300))
    #expect(frame == CGRect(x: -1270, y: 980, width: 620, height: 300))
    #expect(NotchGeometry.frame(screen: screen, size: CGSize(width: 620, height: 300), centerX: -10)?.maxX == screen.maxX)
}

@Test func geometryRejectsInvalidInputs() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    #expect(NotchGeometry.frame(screen: screen, size: CGSize(width: 1001, height: 300)) == nil)
    #expect(NotchGeometry.frame(screen: screen, size: CGSize(width: CGFloat.nan, height: 300)) == nil)
    #expect(NotchGeometry.frame(screen: screen, size: CGSize(width: 620, height: 0)) == nil)
    #expect(NotchGeometry.frame(screen: .zero, size: CGSize(width: 10, height: 10)) == nil)
}

@Test func staleNoticeCannotDismissNewNotice() throws {
    let now = Date(timeIntervalSince1970: 1000)
    var state = NoticeState()
    let firstValue = state.show(title: "First", message: "", now: now, duration: 2)
    let secondValue = state.show(title: "Second", message: "", now: now, duration: 5)
    let first = try #require(firstValue)
    let second = try #require(secondValue)
    #expect(state.current?.id == second) // the newer notice of the same kind takes the place of the first
    state.dismiss(id: first)
    #expect(state.current?.id == second)
    state.expire(at: now.addingTimeInterval(2))
    #expect(state.current?.id == second)
    state.expire(at: now.addingTimeInterval(5))
    #expect(state.current == nil)
    let invalid = state.show(title: "Invalid", message: "", now: now, duration: .nan)
    #expect(invalid == nil)
}

private func fixtureDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cam-notch-tests-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

@Test func trayPersistsDeduplicatesAndNeverDeletesOriginal() throws {
    let root = try fixtureDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let original = root.appendingPathComponent("original.txt")
    let bytes = Data("Fixture; no personal file".utf8)
    try bytes.write(to: original)
    let file = root.appendingPathComponent("state/tray.json")
    var store = try TrayStore(file: file)
    try store.add([original, original])
    #expect(store.items.count == 1)
    var reopened = try TrayStore(file: file)
    #expect(reopened.items == store.items)
    #expect(try reopened.items[0].resolve().standardizedFileURL == original.standardizedFileURL)
    try reopened.remove(id: reopened.items[0].id)
    #expect(try TrayStore(file: file).items.isEmpty)
    #expect(try Data(contentsOf: original) == bytes)
}

@Test func corruptedTrayCannotBeOverwrittenByConstruction() throws {
    let root = try fixtureDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("tray.json")
    let bytes = Data("{invalid JSON".utf8)
    try bytes.write(to: file)
    #expect(throws: (any Error).self) { try TrayStore(file: file) }
    #expect(try Data(contentsOf: file) == bytes)
}

@Test func trayCapacityFailureDoesNotCommitPartialBatch() throws {
    let root = try fixtureDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let urls = try (0..<129).map { index in
        let url = root.appendingPathComponent("fixture-\(index).txt")
        try Data([0]).write(to: url)
        return url
    }
    let file = root.appendingPathComponent("state/tray.json")
    var store = try TrayStore(file: file)
    #expect(throws: TrayError.self) { try store.add(urls) }
    #expect(store.items.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
}

@Test func trayReadIsBoundedAndPreservesOversizedStore() throws {
    let root = try fixtureDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("tray.json")
    let size = 8 * 1_024 * 1_024 + 1
    try Data(repeating: 0, count: size).write(to: file)
    #expect(throws: TrayError.self) { try TrayStore(file: file) }
    #expect(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == size)
}

@Test func trayRejectsNonFileAndRollsBackFailedWrites() throws {
    let root = try fixtureDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let blocker = root.appendingPathComponent("not-a-directory")
    try Data([1]).write(to: blocker)
    let original = root.appendingPathComponent("original.txt")
    try Data([2]).write(to: original)
    var store = try TrayStore(file: blocker.appendingPathComponent("tray.json"))
    #expect(throws: (any Error).self) { try store.add([URL(string: "https://example.invalid/file")!]) }
    #expect(throws: (any Error).self) { try store.add([original]) }
    #expect(store.items.isEmpty)
    #expect(try Data(contentsOf: original) == Data([2]))
}
