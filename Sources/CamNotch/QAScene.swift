#if CAMNOTCH_QA
import AppKit
import CamNotchCore

/// QA builds only (`CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA scripts/build-app.sh`): stages the activities named in CAMNOTCH_QA,
/// comma-separated, for screenshots of states that cannot be produced on demand: call, mic, camera, recording, paused,
/// no-media, event-now, files=N, compact, settings, expand=<tab>. Capture times start 104 s back so timers show minutes.
extension AppModel {
    func stageQAScene() {
        guard let scene = ProcessInfo.processInfo.environment["CAMNOTCH_QA"] else { return }
        let items = scene.split(separator: ",").map(String.init)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3)) // the player's first state
            var state = CaptureState()
            if items.contains("call") { state.microphone.append("com.apple.FaceTime"); state.camera = true }
            if items.contains("mic") { state.microphone.append("com.apple.VoiceMemos") }
            if items.contains("camera") { state.camera = true }
            if items.contains("recording") { state.screen = true }
            CaptureProvider.qaFrozen = true
            capture.reset()
            capture.apply(state, at: Date() - 104)
            if items.contains("paused") { media.qaPause() }
            if items.contains("no-media") { media.qaClear() }
            if items.contains("event-now") {
                let now = Date()
                calendar.qaShow(CalendarEntry(id: "qa", title: "Họp nhóm thiết kế", start: now - 15 * 60, end: now + 20 * 60,
                                              allDay: false, calendarName: "Work", calendarColor: .systemOrange, meetingURL: nil))
            }
            for item in items where item.hasPrefix("files=") { qaHold(Int(item.dropFirst(6)) ?? 0) }
            if items.contains("compact") { preferences.compactIsland = true } // saved: back up the defaults domain first
            if items.contains("settings") { showSettings?(.general) }
            for item in items where item.hasPrefix("expand=") { presentActivity?(ActivityTab(rawValue: String(item.dropFirst(7)))) }
        }
    }
}
#endif
