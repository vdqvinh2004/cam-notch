import AppKit
import SwiftUI
import CamNotchCore

private struct Fixture: Identifiable {
    let id: String
    let notice: Notice
    var options = NoticePreferences()
}

@main
private enum NoticeBatchVisualProbe {
    @MainActor static func main() throws {
        guard (2...3).contains(CommandLine.arguments.count) else { throw NSError(domain: "probe.arguments", code: 1) }
        NSApplication.shared.setActivationPolicy(.prohibited)
        var fixtures: [Fixture] = []
        func add(_ title: String, message: String = "Synthetic fixture", kind: NoticeKind,
                 level: NoticeLevel? = nil, connection: ConnectivityChange? = nil, output: AudioOutputNotice? = nil,
                 options: NoticePreferences = NoticePreferences()) {
            var state = NoticeState()
            state.show(title: title, message: message, now: Date(), duration: 8,
                       level: level, kind: kind, connection: connection, audioOutput: output)
            fixtures.append(Fixture(id: title, notice: state.current!, options: options))
        }
        add("Low Mac battery", kind: .battery, level: NoticeLevel(kind: .battery, value: 0.19))
        add("Power connected", message: "67%", kind: .power)
        add("On battery power", message: "67%", kind: .power)
        add("Battery fully charged", message: "100%", kind: .power)
        add("Low Power Mode on", message: "19%", kind: .lowPower)
        add("Low Power Mode off", message: "67%", kind: .lowPower)
        add("Low peripheral battery", message: "Headphones · Left 19%; Case 10%", kind: .peripheralBattery)
        let device = ConnectedPeripheral(id: "fixture", name: "Test headphones", battery: PeripheralBattery(values: ["left": 85, "right": 70, "case": 55]), appearance: .headphones)
        add("Bluetooth connected", kind: .connectivity, connection: ConnectivityChange(device: device, connected: true))
        add("Bluetooth disconnected", kind: .connectivity, connection: ConnectivityChange(device: device, connected: false))
        add("Output Mac", kind: .audioOutput, output: AudioOutputNotice(name: "Built-in speakers", appearance: .mac))
        add("Output headphones", kind: .audioOutput, output: AudioOutputNotice(name: "Headphones fallback", appearance: .headphones))
        add("Volume", kind: .volume, level: NoticeLevel(kind: .volume, value: 0.65))
        add("Muted", kind: .volume, level: NoticeLevel(kind: .volume, value: 0.65, muted: true))
        add("Brightness", kind: .brightness, level: NoticeLevel(kind: .brightness, value: 0.7))
        add("Calendar event soon", message: "1 selected calendar event(s).", kind: .calendar)
        add("Calendar event starting", message: "1 selected calendar event(s).", kind: .calendar)
        add("Calendar event ended", message: "1 selected calendar event(s).", kind: .calendar)
        add("Time to leave", message: "Allow about 15 min travel plus 5 min buffer.", kind: .calendar)
        add("On the hour", message: "12:00", kind: .hourly)
        add("Now Playing fixture", message: "Artist fixture", kind: .media)
        add("Focus on", message: "Work fixture", kind: .focus)
        add("Focus off", message: "", kind: .focus)
        add("Timer finished", message: "Your countdown has ended.", kind: .timer)
        var accent = NoticePreferences(); accent.style = .accent
        add("Accent level", kind: .volume, level: NoticeLevel(kind: .volume, value: 0.5), options: accent)
        var glow = NoticePreferences(); glow.style = .glow; glow.showPercentage = false
        add("Glow without percent", kind: .brightness, level: NoticeLevel(kind: .brightness, value: 0.6), options: glow)
        var decibel = NoticePreferences(); decibel.style = .decibel
        add("Validated dB", kind: .volume, level: NoticeLevel(kind: .volume, value: 0.65, decibels: -35), options: decibel)
        add("Unknown dB", kind: .volume, level: NoticeLevel(kind: .volume, value: 0.65), options: decibel)
        func column(_ items: [Fixture]) -> some View {
            VStack(spacing: 10) {
                ForEach(items) { fixture in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fixture.id).font(.caption).foregroundStyle(.secondary)
                        NoticeView(notice: fixture.notice, options: fixture.options)
                            .environment(\.colorScheme, .dark) // Production NotchView owns a dark surface in both system appearances.
                            .frame(width: 338, height: 64).background(.black, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
        let half = fixtures.count / 2
        let root = HStack(alignment: .top, spacing: 20) {
            column(Array(fixtures.prefix(half)))
            column(Array(fixtures.suffix(from: half)))
        }.padding(20).background(Color(nsColor: .windowBackgroundColor)).preferredColorScheme(CommandLine.arguments.last == "light" ? .light : .dark)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 736, height: 1450), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.9))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw NSError(domain: "probe.bitmap", code: 1) }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw NSError(domain: "probe.png", code: 1) }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("PASS: \(fixtures.count) production notice fixtures rendered; no providers, permissions or sound started")
    }
}
