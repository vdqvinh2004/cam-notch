import AppKit
import SwiftUI
import CamKit
import CamNotchCore

typealias Live = PanelPresentation.Live

@MainActor enum LiveText {
    static func label(_ live: Live, model: AppModel) -> String {
        switch live {
        case .call:
            switch model.capture.callReading?.kind {
            case .video?: tr("FaceTime video call")
            case .audio?: tr("FaceTime audio call")
            case .phone?: tr("Phone call through iPhone")
            case nil: trf("Call in %@", model.capture.call.flatMap { AppIdentity.name($0.app) } ?? tr("an app"))
            }
        case .recording: tr("Screen recording")
        case .capture:
            if let app = model.capture.state.microphone.first {
                trf("%@ is using the microphone", AppIdentity.name(app) ?? tr("An app"))
            } else { tr("Camera in use") }
        case .transfer:
            if let transfer = model.transfers.current { trf("%@: %@", kind(transfer.kind), transfer.name) } else { tr("Transfer") }
        case .files(let count): trf("Files · %lld", count)
        case .media(let track): track.title
        case .event: model.calendar.entries.first { if case .event(let id) = live { $0.id == id } else { false } }
            .map { $0.title.isEmpty ? tr("Untitled event") : $0.title } ?? tr("Calendar")
        }
    }
    /// What VoiceOver reads after the label: the live data the wings show.
    static func value(_ live: Live, model: AppModel) -> Text {
        switch live {
        case .call where model.capture.callRinging: Text(tr("Calling…"))
        case .call(let since), .recording(let since), .capture(let since): Text(since, style: .relative)
        case .transfer:
            if let fraction = model.transfers.current?.fraction { Text(fraction, format: .percent.precision(.fractionLength(0))) }
            else { Text(verbatim: "") }
        case .media: Text(model.media.snapshot.playing ? tr("Playing") : tr("Paused"))
        case .event: model.liveEvent.map { Text(EventCountdown.text($0, at: Date())) } ?? Text(verbatim: "")
        case .files: Text(verbatim: "")
        }
    }
    static func kind(_ kind: Transfer.Kind) -> String {
        switch kind {
        case .download: tr("Downloading")
        case .airDrop: tr("Receiving with AirDrop")
        case .copy: tr("Copying")
        }
    }
    static func symbol(_ kind: Transfer.Kind) -> String {
        switch kind {
        case .download: "arrow.down.circle"
        case .airDrop: "dot.radiowaves.up.forward"
        case .copy: "doc.on.doc"
        }
    }
}

/// The left wing of the compact island: what the activity is and its name, cut short with an ellipsis when long.
struct LiveLeading: View {
    let live: Live
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One explicit stack, so the island can measure the same layout it shows. The compact island (Settings) shows the
    /// mark alone; the trailing wing keeps its live data either way.
    var body: some View {
        let compact = model.preferences.compactIsland
        HStack(spacing: 8) {
            mark(compact: compact)
            if !compact, let name {
                Text(name).lineLimit(1).truncationMode(live.kind == "transfer" ? .middle : .tail) // a file keeps its extension
            }
        }
    }

    @ViewBuilder private func mark(compact: Bool) -> some View {
        switch live {
        case .media:
            MediaArtwork(image: model.media.artworkImage, size: 22, radius: IslandWorkspace.innerRadius).equatable()
        case .event:
            if let event = model.liveEvent {
                // Beside its title a dot is enough; alone, the calendar symbol says what it is.
                if compact { Image(systemName: "calendar").foregroundStyle(Color(nsColor: event.calendarColor)) }
                else { Circle().fill(Color(nsColor: event.calendarColor)).frame(width: 8, height: 8).accessibilityHidden(true) }
            }
        case .files:
            Image(systemName: "tray.full.fill").frame(width: 20, height: 20).foregroundStyle(.blue)
        case .call:
            AppIcon(bundleID: model.capture.callMark, fallback: "phone.fill", tint: .green)
        case .recording:
            Image(systemName: "record.circle.fill").foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !reduceMotion)
        case .capture:
            let state = model.capture.state
            AppIcon(bundleID: state.microphone.first, fallback: state.camera ? "video.fill" : "mic.fill",
                    tint: state.microphone.isEmpty ? .green : .orange)
        case .transfer:
            if let transfer = model.transfers.current { Image(systemName: LiveText.symbol(transfer.kind)).foregroundStyle(.blue) }
        }
    }

    private var name: String? {
        switch live {
        case .media(let track): track.title
        case .event: model.liveEvent.map { $0.title.isEmpty ? tr("Untitled event") : $0.title }
        case .files: tr("Files")
        case .call:
            switch model.capture.callReading?.kind {
            case .video?: tr("FaceTime Video")
            case .audio?: tr("FaceTime Audio")
            case .phone?: tr("iPhone")
            case nil: model.capture.call.flatMap { AppIdentity.name($0.app) } ?? tr("Call")
            }
        case .recording: tr("Recording")
        case .capture:
            model.capture.state.microphone.first.flatMap(AppIdentity.name) ?? (model.capture.state.camera ? tr("Camera") : tr("Microphone"))
        case .transfer: model.transfers.current?.name
        }
    }
}

/// The second activity, detached to the right of the island like the iPhone's second Live Activity.
struct LiveBubble: View {
    let live: Live
    let model: AppModel
    let presentation: PanelPresentation
    let diameter: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let more = presentation.overflow(in: model)
        let label = more > 0 ? trf("%@, and %lld more", LiveText.label(live, model: model), more) : LiveText.label(live, model: model)
        Button {
            presentation.open(live, in: model)
        } label: {
            LiveGlyph(live: live, model: model, diameter: diameter)
                .background(Color.black, in: Circle())
                // A track's position runs round the rim, as it runs round the island when the track is the first activity.
                .overlay {
                    if case .media = live, model.media.status == .ready, model.media.snapshot.duration > 0 {
                        TrackProgressOutline(media: model.media.snapshot, tint: model.media.artworkTint ?? .white,
                                             outline: .circle(lineWidth: 2.5))
                    }
                }
                // A third activity or more: a count on the rim, inside the bubble's own square (no wider over the status items).
                .overlay(alignment: .bottomTrailing) {
                    if more > 0 {
                        Text(verbatim: "+\(more)").font(.system(size: 9, weight: .bold)).monospacedDigit()
                            .padding(.horizontal, 3).frame(minWidth: 14, minHeight: 14)
                            .background(Color(white: 0.28), in: Capsule()).foregroundStyle(.white)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Circle())
                // Under the pointer it grows a little, as the island does; with hover to open, the island opens on its page.
                .scaleEffect(presentation.bubbleHovered ? 1.1 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: presentation.bubbleHovered)
        }
        .buttonStyle(.plain)
        // With hover to open, the island opens long before a tooltip would show.
        .help(model.preferences.expandOnHover ? "" : label)
        .accessibilityLabel(label)
    }
}

/// The second activity in the detached bubble: one glyph with live data where it fits (minutes, a count, a ring).
struct LiveGlyph: View {
    let live: Live
    let model: AppModel
    let diameter: CGFloat

    var body: some View {
        content
            .font(.system(size: diameter * 0.45, weight: .semibold))
            .frame(width: diameter, height: diameter)
    }

    @ViewBuilder private var content: some View {
        switch live {
        case .call: Image(systemName: "phone.fill").foregroundStyle(.green)
        case .recording: Image(systemName: "record.circle.fill").foregroundStyle(.red)
        case .files(let count):
            // Live data, not only a logo (HIG): how many files the tray holds.
            if count > 0, count < 100 {
                Text(count, format: .number).monospacedDigit().font(.system(size: diameter * 0.42, weight: .bold)).foregroundStyle(.blue)
            } else { Image(systemName: "tray.full.fill").foregroundStyle(.blue) }
        case .capture: CaptureIndicators(state: model.capture.state, first: true)
        case .media:
            MediaArtwork(image: model.media.artworkImage, size: diameter - 8).equatable().clipShape(Circle())
        case .event:
            if let event = model.liveEvent { EventMinutes(event: event, diameter: diameter) }
            else { Image(systemName: ActivityTab.calendar.symbol) }
        case .transfer:
            if let transfer = model.transfers.current {
                Group {
                    if let fraction = transfer.fraction { LevelRing(percent: LevelRing.percent(fraction), size: diameter - 8) }
                    else {
                        ProgressRing(fraction: nil, size: diameter - 8)
                            .overlay { Image(systemName: "arrow.down").font(.system(size: diameter * 0.3, weight: .bold)) }
                    }
                }.foregroundStyle(.blue)
            }
        }
    }
}

/// The minimal event: minutes until it starts in the calendar's colour, then the calendar symbol once it has begun.
private struct EventMinutes: View {
    let event: CalendarEntry
    let diameter: CGFloat
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let seconds = event.start.timeIntervalSince(context.date)
            let minutes = seconds > 0 ? Int((seconds / 60).rounded(.up)) : 0
            Group {
                if minutes > 0, minutes < 100 {
                    Text(trf("%lldm", minutes)).monospacedDigit().font(.system(size: diameter * 0.36, weight: .bold))
                } else { Image(systemName: ActivityTab.calendar.symbol) }
            }
            .foregroundStyle(Color(nsColor: event.calendarColor))
        }
    }
}

/// The same colours as the menu bar's privacy indicators: orange microphone, green camera.
/// The Live page: the activities without a page of their own (a call or microphone and camera use, a screen recording, a
/// transfer), each with its app, what it is, how long or how far, and a way to its app or file.
struct LiveActivityPage: View {
    let lives: [Live]
    let model: AppModel
    let presentation: PanelPresentation
    var body: some View {
        VStack(spacing: 12) {
            ForEach(lives, id: \.kind) { live in LiveRow(live: live, model: model) { presentation.open(live, in: model) } }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct LiveRow: View {
    let live: Live
    let model: AppModel
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            value.font(.title3.weight(.semibold)).monospacedDigit().fixedSize()
            // Rows without a button keep its room, so the times line up.
            if let action { IslandIconButton(symbol: action.symbol, label: action.label, action: open) }
            else { Color.clear.frame(width: 24, height: 24).accessibilityHidden(true) }
        }
    }

    private var app: String? {
        switch live {
        case .call: model.capture.callMark
        case .capture: model.capture.state.microphone.first
        default: nil
        }
    }
    @ViewBuilder private var icon: some View {
        switch live {
        case .call: AppIcon(bundleID: app, fallback: "phone.fill", tint: .green, size: 28)
        case .capture: AppIcon(bundleID: app, fallback: "video.fill", tint: .green, size: 28)
        case .recording: Image(systemName: "record.circle.fill").font(.title2).foregroundStyle(.red)
        case .transfer: Image(systemName: model.transfers.current.map { LiveText.symbol($0.kind) } ?? "arrow.down.circle")
            .font(.title2).foregroundStyle(.blue)
        default: EmptyView()
        }
    }
    private var title: String {
        switch live {
        case .call: app.flatMap(AppIdentity.name) ?? tr("Call")
        case .capture: app.flatMap(AppIdentity.name) ?? tr("Camera")
        case .recording: tr("Screen recording")
        case .transfer: model.transfers.current?.name ?? tr("Transfer")
        default: ""
        }
    }
    /// What it uses or does, as the menu bar's indicators would say.
    private var detail: String {
        let state = model.capture.state
        switch live {
        case .call: return state.camera ? tr("Video call") : tr("Audio call")
        case .capture:
            if state.microphone.isEmpty { return tr("Camera") }
            return state.camera ? tr("Microphone and camera") : tr("Microphone")
        case .recording(let since): return trf("Started %@", since.formatted(date: .omitted, time: .shortened))
        case .transfer: return model.transfers.current.map { LiveText.kind($0.kind) } ?? ""
        default: return ""
        }
    }
    @ViewBuilder private var value: some View {
        switch live {
        case .call(let since):
            if model.capture.callRinging { Text(tr("Calling…")).foregroundStyle(.secondary) }
            else { Text(since, style: .timer).foregroundStyle(.green) }
        case .capture(let since): Text(since, style: .timer).foregroundStyle(model.capture.state.microphone.isEmpty ? Color.green : Color.orange)
        case .recording(let since): Text(since, style: .timer).foregroundStyle(.red)
        case .transfer:
            if let fraction = model.transfers.current?.fraction {
                Text(fraction, format: .percent.precision(.fractionLength(0))).foregroundStyle(.blue)
            }
        default: EmptyView()
        }
    }
    /// The app to bring forward, or the file to show; a screen recording's app is not known.
    private var action: (symbol: String, label: String)? {
        switch live {
        case .call, .capture: app.map { ("arrow.up.forward.app", trf("Open %@", AppIdentity.name($0) ?? $0)) }
        case .transfer: model.transfers.current?.url == nil ? nil : ("folder", tr("Show in Finder"))
        default: nil
        }
    }
}

struct CaptureIndicators: View {
    let state: CaptureState
    var first = false
    var body: some View {
        HStack(spacing: 4) {
            if !state.microphone.isEmpty { Image(systemName: "mic.fill").foregroundStyle(.orange) }
            if state.camera && !(first && !state.microphone.isEmpty) { Image(systemName: "video.fill").foregroundStyle(.green) }
        }.accessibilityHidden(true)
    }
}

/// A level as a ring with its number inside, as the iPhone shows AirPods' battery. No "%": the ring says it is a share.
struct LevelRing: View {
    let percent: Int
    let size: CGFloat
    /// Rounded down, so a transfer shows 100 only once it is done.
    static func percent(_ fraction: Double) -> Int { min(100, max(0, Int(fraction * 100))) }
    var body: some View {
        ProgressRing(fraction: Double(percent) / 100, size: size)
            .overlay {
                Text(percent, format: .number).monospacedDigit()
                    .font(.system(size: size * (percent >= 100 ? 0.36 : 0.41), weight: .bold)) // "100" still fits
            }
            .accessibilityRepresentation { Text(Double(percent) / 100, format: .percent.precision(.fractionLength(0))) }
    }
}

struct ProgressRing: View {
    let fraction: Double?
    let size: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
            Circle().trim(from: 0, to: fraction ?? 0.25)
                .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(fraction == nil ? 0.5 : 1) // unknown size: a fixed quarter arc, no spinning
        }
        .frame(width: size, height: size) // no animation: a 0.3 s ease every second redrew ~18 frames/s for a 16 pt ring
        .accessibilityHidden(true)
    }
}

private struct AppIcon: View {
    let bundleID: String?
    let fallback: String
    let tint: Color
    var size: CGFloat = 20
    var body: some View {
        if let bundleID, let icon = AppIdentity.icon(bundleID) {
            Image(nsImage: icon).resizable().frame(width: size, height: size).accessibilityHidden(true)
        } else {
            Image(systemName: fallback).foregroundStyle(tint).frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}
