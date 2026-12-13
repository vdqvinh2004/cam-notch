import Foundation
import Testing
import CamNotchCore
@testable import CamNotch

@Test @MainActor func urgentNoticeDoesNotChangePinnedActivityOrAcceptHardwarePreemption() throws {
    let suite = "CamNotchTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(defaults: defaults, trayFile: directory.appendingPathComponent("tray.json"))
    let presentation = PanelPresentation()
    presentation.expand(tab: .files)
    let now = Date()
    _ = model.notices.show(title: "Low battery", message: "", now: now, duration: 8, kind: .battery)
    let timer = try #require(model.notices.current)
    #expect(timer.kind == .battery)
    _ = model.notices.show(title: "Brightness", message: "", now: now, duration: 1.5,
                            level: NoticeLevel(kind: .brightness, value: 0.4))
    #expect(model.notices.current?.id == timer.id)
    #expect(presentation.expanded)
    #expect(presentation.pinned)
    #expect(presentation.tab == .files)
    model.notices.expire(at: now.addingTimeInterval(8))
    #expect(model.notices.current == nil)
    #expect(presentation.expanded)
    #expect(presentation.tab == .files)
    presentation.stop()
}
