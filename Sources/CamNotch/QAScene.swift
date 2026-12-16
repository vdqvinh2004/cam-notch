#if CAMNOTCH_QA
import AppKit
import CamNotchCore

/// QA builds only (`CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA scripts/build-app.sh`): stages the activities named in CAMNOTCH_QA,
/// comma-separated, for screenshots of states that cannot be produced on demand: call, mic, camera, recording, paused,
/// no-media, event-now, files=N, compact, settings, expand=<tab>, settings=<pane>, devices, lock-off, notice=airpods|airpods-off|power|focus|output|volume|brightness|mute|accessory|hourly|download, transfer=<0–100>. Capture times start 104 s back so timers show minutes.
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
            for item in items where item.hasPrefix("transfer=") { transfers.qaShow((Double(item.dropFirst(9)) ?? 0) / 100) }
            for item in items where item.hasPrefix("notice=") { qaNotice(String(item.dropFirst(7))) }
            if items.contains("compact") { preferences.compactIsland = true } // saved: back up the defaults domain first
            if items.contains("settings") { showSettings?(.general) }
            for item in items where item.hasPrefix("settings=") { showSettings?(SettingsPane(rawValue: String(item.dropFirst(9)))) }
            if items.contains("devices") {
                connectivity.qaShow([
                    ConnectedPeripheral(id: "qa1", name: "AirPods Pro", battery: PeripheralBattery(values: ["left": 82, "right": 76, "case": 40]), appearance: .headphones, appleProductID: 0x2024),
                    ConnectedPeripheral(id: "qa2", name: "Magic Keyboard with Touch ID and Numeric Keypad", battery: PeripheralBattery(values: ["single": 64]), appearance: .keyboard),
                    ConnectedPeripheral(id: "qa3", name: "MX Master 3S", appearance: .pointer),
                ])
            }
            if items.contains("lock-off") { lockScreen.widgets = false } // saved: back up the defaults domain first
            for item in items where item.hasPrefix("expand=") { presentActivity?(ActivityTab(rawValue: String(item.dropFirst(7)))) }
        }
    }

    private func qaNotice(_ name: String) {
        let now = Date()
        notices.clear() // a real notice (low battery) would otherwise show ahead of the staged one
        switch name {
        case "airpods":
            let pods = ConnectedPeripheral(id: "qa", name: "AirPods Pro", battery: PeripheralBattery(values: ["left": 82, "right": 76, "case": 40]),
                                           appearance: .headphones, appleProductID: 0x2024)
            _ = notices.show(title: tr("Bluetooth connected"), message: pods.name, now: now, duration: 30,
                             connection: ConnectivityChange(device: pods, connected: true))
        case "airpods-off":
            _ = notices.show(title: tr("Bluetooth disconnected"), message: "AirPods Pro", now: now, duration: 30,
                             connection: ConnectivityChange(device: ConnectedPeripheral(id: "qa", name: "AirPods Pro", appearance: .headphones, appleProductID: 0x2024), connected: false))
        case "power": _ = notices.show(title: tr("Power connected"), message: "64%", now: now, duration: 30, kind: .power, percent: 64, active: true)
        case "focus": _ = notices.show(title: tr("Focus on"), message: tr("Focus"), now: now, duration: 30, kind: .focus, active: true)
        case "output":
            _ = notices.show(title: tr("Audio output"), message: "AirPods Pro", now: now, duration: 30,
                             audioOutput: AudioOutputNotice(name: "AirPods Pro", appearance: .headphones), percent: 60, active: false)
        case "volume":
            _ = notices.show(title: tr("Volume"), message: "", now: now, duration: 30, level: NoticeLevel(kind: .volume, value: 0.62))
        case "brightness":
            _ = notices.show(title: tr("Brightness"), message: "", now: now, duration: 30, level: NoticeLevel(kind: .brightness, value: 0.45))
        case "mute": _ = notices.show(title: tr("Muted"), message: "MacBook Pro Speakers", now: now, duration: 30, kind: .volume, active: true)
        case "accessory":
            _ = notices.show(title: tr("Low peripheral battery"), message: "", now: now, duration: 30, kind: .peripheralBattery,
                             percent: 15, device: ConnectedPeripheral(id: "qa", name: "AirPods Pro", appearance: .headphones, appleProductID: 0x2024))
        case "hourly":
            _ = notices.show(title: tr("On the hour"), message: now.formatted(date: .omitted, time: .shortened), now: now, duration: 30, kind: .hourly)
        case "download":
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bao-cao-tong-ket-du-an-CamNotch-quy-4-2026-ban-cuoi-cung.pdf")
            FileManager.default.createFile(atPath: file.path, contents: Data())
            _ = notices.show(title: tr("Download finished"), message: file.lastPathComponent, now: now, duration: 30, kind: .transfer, url: file)
        default: break
        }
    }
}
#endif
