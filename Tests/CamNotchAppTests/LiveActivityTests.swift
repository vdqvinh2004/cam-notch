import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@MainActor private func fixture() throws -> (model: AppModel, root: URL, cleanup: () -> Void) {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("held"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("target"), withIntermediateDirectories: true)
    let model = AppModel(defaults: defaults, trayFile: root.appendingPathComponent("tray.json"))
    return (model, root, { model.stop(); defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) })
}

@Test @MainActor func movingTheTrayMovesEveryFileButNeverOverwrites() throws {
    let (model, root, cleanup) = try fixture()
    defer { cleanup() }
    let held = root.appendingPathComponent("held"), target = root.appendingPathComponent("target")
    for name in ["a.txt", "b.txt"] { try Data(name.utf8).write(to: held.appendingPathComponent(name)) }
    try Data("keep".utf8).write(to: target.appendingPathComponent("b.txt"))
    model.addFiles([held.appendingPathComponent("a.txt"), held.appendingPathComponent("b.txt")])
    #expect(model.trayItems.count == 2)

    model.moveTray(to: target)

    #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("a.txt").path))
    #expect(!FileManager.default.fileExists(atPath: held.appendingPathComponent("a.txt").path))
    #expect(try String(contentsOf: target.appendingPathComponent("b.txt"), encoding: .utf8) == "keep")
    #expect(FileManager.default.fileExists(atPath: held.appendingPathComponent("b.txt").path))
    #expect(model.trayItems.map(\.name) == ["b.txt"])
    #expect(model.error != nil)
}

@Test @MainActor func onlyFilesThatLeftTheirPlaceAreForgotten() throws {
    let (model, root, cleanup) = try fixture()
    defer { cleanup() }
    let held = root.appendingPathComponent("held")
    let moved = held.appendingPathComponent("moved.txt"), stayed = held.appendingPathComponent("stayed.txt")
    for url in [moved, stayed] { try Data().write(to: url) }
    model.addFiles([moved, stayed])
    let entries = zip(model.trayItems, [moved, stayed]).map { (item: $0, url: $1) }
    try FileManager.default.moveItem(at: moved, to: root.appendingPathComponent("target/moved.txt"))

    model.forgetMoved(entries)

    #expect(model.trayItems.map(\.name) == ["stayed.txt"])
}

@Test @MainActor func heldFilesComeBeforeTheWeatherWhichIsAlwaysLast() throws {
    let (model, root, cleanup) = try fixture()
    defer { cleanup() }
    let presentation = PanelPresentation()
    defer { presentation.stop() }
    #expect(presentation.pages(in: model) == [.weather])
    #expect(presentation.page(in: model) == .weather)

    let file = root.appendingPathComponent("held/a.txt")
    try Data().write(to: file)
    model.addFiles([file])
    #expect(presentation.pages(in: model) == [.files, .weather])
    #expect(presentation.live(in: model) == .files(1))

    presentation.dismiss(in: model) // hiding the compact activity keeps its page
    #expect(presentation.live(in: model) == nil)
    #expect(presentation.pages(in: model) == [.files, .weather])
}
