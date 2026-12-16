import AppKit
import ImageIO
import SwiftUI
import CamNotchCore

/// A compact notice's leading wing, by the island's one rule for wings: what it is (a mark) and its name (the device, the
/// file, the Focus, else the notice); the trailing wing holds its state and values.
struct NoticeLeading: View {
    let notice: Notice
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            mark.frame(minWidth: 20, minHeight: 20)
            if let name { Text(name).lineLimit(1).truncationMode(notice.kind == .transfer ? .middle : .tail) } // a file keeps its extension
        }
        .accessibilityRepresentation { Text(notice.title).accessibilityValue(notice.message) }
    }

    @ViewBuilder private var mark: some View {
        if let url = iconURL {
            DeviceIcon(url: url, symbol: symbol)
        } else if notice.kind == .transfer, let file = notice.url {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
        }
    }

    /// The device's own picture where macOS has one: the output's, which for AirPods is the right model.
    private var iconURL: URL? {
        switch notice.kind {
        case .audioOutput:
            // A route that just switched may have no picture yet: read the live output's while it is the same device.
            guard let shown = notice.audioOutput else { return nil }
            if let url = shown.iconURL { return url }
            guard let output = model.audio.state.output, output.uid == shown.uid, output.appearance != .mac else { return nil }
            return output.iconURL
        case .volume:
            // Volume is the current output's: its own picture, as the output notice shows it.
            guard let output = model.audio.state.output, output.appearance != .mac else { return nil }
            return output.iconURL
        case .connectivity:
            guard let device = notice.connection?.device, notice.connection?.connected == true,
                  let output = model.audio.state.output, device.carries(outputUID: output.uid), output.appearance != .mac else { return nil }
            return output.iconURL
        default: return nil
        }
    }
    private var symbol: String {
        switch notice.kind {
        // The live device: its model may be read after the notice was made.
        case .connectivity: notice.connection.map { change in
            (model.connectivity.devices.first { $0.id == change.device.id } ?? change.device).symbol
        } ?? "antenna.radiowaves.left.and.right"
        case .audioOutput: notice.audioOutput.map { outputSymbol(uid: $0.uid, appearance: $0.appearance) } ?? "speaker.wave.2.fill"
        case .volume: model.audio.state.output.map { outputSymbol(uid: $0.uid, appearance: $0.appearance) } ?? "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .power: notice.active == true ? "bolt.fill" : "bolt.slash.fill"
        case .lowPower, .battery: "battery.25percent"
        case .peripheralBattery: notice.device?.symbol ?? "headphones"
        case .focus: "moon.fill"
        case .hourly: "clock"
        case .transfer: "arrow.down.circle.fill"
        default: "bell"
        }
    }
    /// A Bluetooth output draws its AirPods or Beats model, as its connection does; else the kind of output.
    private func outputSymbol(uid: String?, appearance: AudioOutputAppearance) -> String {
        uid.flatMap { model.connectivity.device(behind: $0)?.modelSymbol } ?? appearance.symbol
    }
    private var tint: Color {
        switch notice.kind {
        case .connectivity: notice.connection?.connected == false ? .secondary : .white
        case .power: notice.active == true ? .green : .secondary
        case .lowPower: notice.active == true ? .yellow : .secondary
        case .battery: .red
        case .peripheralBattery: .orange
        case .focus: notice.active == true ? .indigo : .secondary
        case .transfer: .blue
        default: .white
        }
    }
    /// The compact island (Settings) shows the mark alone, as it does for activities.
    private var name: String? {
        guard !model.preferences.compactIsland else { return nil }
        switch notice.kind {
        case .connectivity: return notice.connection?.device.name
        case .audioOutput: return notice.audioOutput?.name
        case .peripheralBattery: return notice.device?.name
        case .focus: return notice.active == true && !notice.message.isEmpty ? notice.message : tr("Focus")
        case .volume, .transfer: return notice.message.isEmpty ? nil : notice.message // the output; the file
        case .brightness: return nil // the mark says it
        default: return notice.title
        }
    }
}

/// A compact notice's trailing wing: its state and values, when it has any worth showing; otherwise it stays closed and the
/// leading wing stands alone. A level is a ring with its number inside; a state is a word (Connected, On, Muted) or a check.
struct NoticeTrailing: View {
    let notice: Notice
    let model: AppModel

    var body: some View {
        if let percent {
            LevelRing(percent: percent, size: 22).foregroundStyle(ringTint(percent)).fixedSize()
        } else if let mark {
            // A state the leading wing does not show is a symbol here, kept short as the trailing wing must be.
            Image(systemName: mark.symbol).font(.system(size: 17)).foregroundStyle(mark.tint)
                .accessibilityLabel(mark.label ?? "").accessibilityHidden(mark.label == nil)
        } else if let word {
            Text(word).foregroundStyle(wordTint).fixedSize()
        }
    }

    private var percent: Int? {
        switch notice.kind {
        // Read live: the device reports its battery a few seconds after the connection is announced.
        case .volume, .brightness: notice.level.flatMap { $0.muted ? nil : Int(($0.value * 100).rounded()) }
        case .connectivity: notice.connection.flatMap { change in
            change.connected ? (model.connectivity.devices.first { $0.id == change.device.id }?.battery ?? change.device.battery).lowest : nil
        }
        case .battery: notice.percent ?? notice.level.map { Int(($0.value * 100).rounded()) }
        case .power, .lowPower, .peripheralBattery: notice.percent
        case .audioOutput: output.muted == true ? nil : output.percent // muted says so instead
        default: nil
        }
    }
    /// The new output's own level (each device keeps its own), read live while it is still the output: a route that is
    /// starting can report a passing level first, and the owner may change it while the notice shows.
    private var output: (percent: Int?, muted: Bool?) {
        let state = model.audio.state
        guard let current = state.output, let uid = notice.audioOutput?.uid, current.uid == uid else { return (notice.percent, notice.active) }
        return (VolumeScalar.percentage(state.volume), state.muted)
    }
    /// Finished, connected or gone: a check or a cross, where a word would be longer ("Đã ngắt kết nối").
    private var mark: (symbol: String, tint: Color, label: String?)? {
        switch notice.kind {
        case .transfer: ("checkmark.circle.fill", .green, nil) // the leading wing already says what finished
        case .connectivity:
            notice.connection.map { $0.connected ? ("checkmark.circle.fill", .green, tr("Connected"))
                                                 : ("xmark.circle.fill", .secondary, tr("Disconnected")) }
        default: nil
        }
    }
    private var word: String? {
        switch notice.kind {
        case .focus: notice.active == true ? tr("On") : tr("Off")
        case .volume: (notice.active ?? notice.level?.muted) == true ? tr("Muted") : tr("Unmuted")
        case .audioOutput: output.muted == true ? tr("Muted") : nil
        case .hourly: notice.message
        default: nil
        }
    }
    private var wordTint: Color {
        switch notice.kind {
        case .focus where notice.active == true: .indigo
        case .hourly: .white
        default: .secondary
        }
    }
    /// The iPhone's battery colours: yellow in Low Power Mode, red when low, otherwise green.
    private func ringTint(_ percent: Int) -> Color {
        switch notice.kind {
        case .battery: .red
        case .peripheralBattery: .orange
        case .audioOutput, .volume, .brightness: .white // a level, not a battery
        case .lowPower where notice.active == true: .yellow
        case .power where model.battery.lowPower: .yellow
        default: percent <= 20 ? .red : .green
        }
    }
}

/// A device-supplied picture, with its symbol while it loads or when it cannot be read.
struct DeviceIcon: View {
    let url: URL
    let symbol: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)) }
        }
        .frame(width: 22, height: 22)
        .task(id: url) { image = Self.load(url) }
    }

    static func load(_ url: URL) -> NSImage? {
        // Device-supplied icons stay local and bounded; unavailable/malformed files use a system symbol.
        guard url.isFileURL,
              let properties = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              properties.isRegularFile == true, let size = properties.fileSize, size <= 4 * 1024 * 1024,
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 4 * 1024 * 1024 + 1), data.count <= 4 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
