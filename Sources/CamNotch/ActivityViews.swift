import AppKit
import CamKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import CamNotchCore

extension ActivityTab {
    var title: String {
        switch self {
        case .media: tr("Playing"); case .calendar: tr("Calendar"); case .weather: tr("Weather"); case .files: tr("Files")
        case .live: tr("Live")
        }
    }
    var symbol: String {
        switch self {
        case .media: "play.square"; case .calendar: "calendar"; case .weather: "cloud.sun"; case .files: "tray"
        case .live: "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: - Layout

/// The expanded island is content only, like an expanded Live Activity: the wings beside the camera carry the activity's
/// name (leading) and its one accessory (trailing), and the body below carries the content. Each running activity has a
/// page, then the weather; they change by swiping, the arrow keys, the page dots or the context menu.
enum ActivityLayout {
    /// `liveRows`: how many activities the Live page lists.
    @MainActor static func bodyHeight(_ tab: ActivityTab, model: AppModel, liveRows: Int = 1) -> CGFloat {
        let status: CGFloat = 60
        return switch tab {
        case .media: model.media.status == .ready ? (model.media.error == nil ? 96 : 112) : status
        case .calendar: model.liveEvent == nil ? status : 64
        case .weather: model.weather.forecast != nil ? 164 : status // the days in columns, as the hours
        case .files: !model.trayAvailable ? status : (model.trayItems.isEmpty ? 84 : 112)
        case .live: 64 + CGFloat(max(0, liveRows - 1)) * 48
        }
    }
}

struct ActivityContent: View {
    let tab: ActivityTab
    let model: AppModel
    let presentation: PanelPresentation
    var body: some View {
        switch tab {
        case .live: LiveActivityPage(lives: presentation.liveRows(in: model), model: model, presentation: presentation)
        case .media: MediaActivity(provider: model.media)
        case .calendar: EventActivity(event: model.liveEvent)
        case .weather: WeatherActivity(provider: model.weather)
        case .files: FileTrayActivity(model: model)
        }
    }
}

/// Leading wing: what this activity is.
struct ActivityIdentity: View {
    let tab: ActivityTab
    let model: AppModel
    var body: some View {
        HStack(spacing: 6) {
            switch tab {
            case .media:
                if let app = model.media.sourceApp {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 16, height: 16)
                    Text(app.deletingPathExtension().lastPathComponent)
                } else {
                    Image(systemName: "music.note")
                    Text(tr("Now Playing"))
                }
            case .calendar:
                Image(systemName: "calendar").foregroundStyle(.red)
                Text(model.liveEvent?.calendarName ?? tr("Calendar"))
            case .weather:
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor)
                Text(tr("Weather"))
            case .files:
                Image(systemName: "tray.full.fill").foregroundStyle(.blue)
                Text(model.trayItems.isEmpty ? tr("Files") : trf("Files · %lld", model.trayItems.count))
            case .live:
                Image(systemName: ActivityTab.live.symbol).foregroundStyle(.green)
                Text(tr("Live"))
            }
        }
        .font(.callout.weight(.medium))
        .lineLimit(1)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Trailing wing: the activity's one secondary action or live indicator.
struct ActivityAccessory: View {
    let tab: ActivityTab
    let model: AppModel
    var body: some View {
        switch tab {
        case .media:
            if model.media.status == .ready && model.media.snapshot.playing { PlayingIndicator(tint: model.media.artworkTint) }
        case .calendar:
            if let event = model.liveEvent { EventCountdown(event: event) }
        case .weather:
            // Opening the page refreshes; the spinner says so.
            if model.weather.refreshing { ProgressView().controlSize(.mini).frame(width: 24, height: 24) }
        case .files:
            // The empty tray has its own Add Files… button.
            if model.trayAvailable && !model.trayItems.isEmpty { IslandIconButton(symbol: "plus", label: tr("Add Files…")) { model.chooseFiles() } }
        case .live:
            EmptyView()
        }
    }
}

/// A small round icon button for the island's dark surface: the hover fill is the only chrome.
struct IslandIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 24
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold))
                .frame(width: size, height: size)
                .background(Color.primary.opacity(hovering ? 0.14 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .help(label).accessibilityLabel(label)
    }
}

/// Four bars that bounce in Core Animation. The render server runs the animation, so a playing track costs the app no
/// frames: a SwiftUI symbol effect or a TimelineView re-rendered the whole island each frame or tick (8–11 % CPU measured).
/// Paused, the bars settle from where they are to four short bars. In the track's artwork colour, as its progress outline
/// is; dim white without one.
struct PlayingIndicator: NSViewRepresentable {
    var playing = true
    var tint: Color?
    func makeNSView(context: Context) -> WaveformBars { WaveformBars() }
    func updateNSView(_ view: WaveformBars, context: Context) {
        view.reduceMotion = context.environment.accessibilityReduceMotion
        view.state = !playing ? .paused : view.reduceMotion ? .still : .bouncing
        view.color = tint.map { NSColor($0).cgColor } ?? WaveformBars.neutral
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WaveformBars, context: Context) -> CGSize? { WaveformBars.size }
}

final class WaveformBars: NSView {
    static let size = CGSize(width: 17, height: 13)
    private static let periods: [CFTimeInterval] = [0.52, 0.71, 0.46, 0.63]
    private let bars: [CALayer] = (0..<4).map { _ in CALayer() }
    enum State { case bouncing, still, paused }
    var state = State.bouncing { didSet { if state != oldValue { configure(from: oldValue) } } }
    var reduceMotion = false
    static let neutral = NSColor(white: 1, alpha: 0.6).cgColor
    var color = WaveformBars.neutral { didSet { if color != oldValue { bars.forEach { $0.backgroundColor = color } } } }

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = color
            bar.cornerRadius = 1.25
            bar.frame = CGRect(x: CGFloat(index) * 4.5 + 0.5, y: 0, width: 2.5, height: Self.size.height)
            layer?.addSublayer(bar)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        configure(from: nil)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { Self.size }

    private func configure(from old: State?) {
        setAccessibilityLabel(state == .paused ? tr("Paused") : tr("Playing"))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (index, bar) in bars.enumerated() {
            // Settle from the height the bar shows now, not from its model value, so pausing mid-bounce does not jump.
            let shown = bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat ?? 1
            bar.removeAllAnimations()
            guard state == .bouncing else {
                let rest: CGFloat = state == .paused ? 0.3 : 1
                bar.transform = CATransform3DMakeScale(1, rest, 1)
                if old != nil, !reduceMotion, abs(shown - rest) > 0.01 {
                    let settle = CABasicAnimation(keyPath: "transform.scale.y")
                    settle.fromValue = shown
                    settle.toValue = rest
                    settle.duration = 0.3
                    settle.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    bar.add(settle, forKey: "settle")
                }
                continue
            }
            let bounce = CABasicAnimation(keyPath: "transform.scale.y")
            bounce.fromValue = 0.3
            bounce.toValue = 1
            bounce.duration = Self.periods[index]
            bounce.autoreverses = true
            bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bounce.isRemovedOnCompletion = false
            // Out of phase; resuming from the short bars, all rise from there and the periods spread them apart.
            if old != .paused { bounce.timeOffset = Self.periods[index] * Double(index) * 0.37 }
            bar.add(bounce, forKey: "bounce")
        }
    }
}

/// One line for anything that is not content yet: unavailable, not connected, empty.
private struct ActivityStatus<Action: View>: View {
    let symbol: String
    let title: String
    var detail: String?
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.secondary).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            action().controlSize(.small).buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Media

struct MediaActivity: View {
    let provider: MediaProvider
    var body: some View {
        if provider.status == .ready {
            let media = provider.snapshot
            let source = provider.sourceApp.map { trf("Open %@", $0.deletingPathExtension().lastPathComponent) }
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button { provider.openSource() } label: {
                        MediaArtwork(image: provider.artworkImage, size: 52, radius: IslandWorkspace.innerRadius).equatable()
                    }
                        .buttonStyle(.plain).disabled(provider.sourceApp == nil)
                        .help(source ?? "").accessibilityLabel(source ?? tr("Artwork"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(media.title).font(.headline).lineLimit(1)
                        let byline = [media.artist, media.album].filter { !$0.isEmpty }.joined(separator: " — ")
                        if !byline.isEmpty { Text(byline).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 2) {
                        MediaButton(symbol: "backward.fill", label: tr("Previous track")) { provider.send(.previousTrack) }
                            .disabled(!media.supports(.previousTrack))
                        MediaButton(symbol: media.playing ? "pause.fill" : "play.fill", label: media.playing ? tr("Pause") : tr("Play"), large: true) {
                            provider.send(.togglePlayPause)
                        }
                        MediaButton(symbol: "forward.fill", label: tr("Next track")) { provider.send(.nextTrack) }
                            .disabled(!media.supports(.nextTrack))
                    }
                }
                if media.duration > 0 {
                    MediaScrubber(media: media, canSeek: media.supports(.seek), inline: true) { provider.seek(to: $0) }
                }
                if let error = provider.error { Text(error).font(.caption).foregroundStyle(.orange).lineLimit(1) }
            }
            .frame(maxHeight: .infinity)
        } else {
            ActivityStatus(symbol: "music.note",
                           title: provider.status == .unavailable ? tr("Now Playing unavailable") : tr("Nothing playing"),
                           detail: provider.status == .unavailable ? tr("macOS did not answer the Now Playing request. Try again after playing something.")
                                                                   : tr("Play something in any app and it shows here.")) {
                Button(tr("Refresh")) { provider.refresh() }
            }
        }
    }
}

struct MediaButton: View {
    let symbol: String
    let label: String
    var large = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(large ? .title2 : .body).contentTransition(.symbolEffect(.replace))
                .frame(width: large ? 40 : 32, height: large ? 40 : 32)
                .background(.white.opacity(hovering ? 0.14 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .help(label).accessibilityLabel(label)
    }
}

/// Track progress that follows the clock; drag or use the arrow keys (VoiceOver: adjust) to seek when the player allows it.
/// `inline` puts the elapsed and remaining times beside the bar instead of under it.
struct MediaScrubber: View {
    let media: MediaData
    let canSeek: Bool
    var inline = false
    let seek: (Double) -> Void
    @State private var dragging: Double?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = dragging ?? media.position(at: context.date)
            let elapsed = Text(timeLabel(position)), remaining = Text(tr("-") + timeLabel(max(0, media.duration - position)))
            Group {
                if inline {
                    HStack(spacing: 10) {
                        elapsed.frame(minWidth: 34, alignment: .trailing)
                        bar(position)
                        remaining.frame(minWidth: 38, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 4) {
                        bar(position)
                        HStack { elapsed; Spacer(); remaining }
                    }
                }
            }
            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            .accessibilityRepresentation {
                Slider(value: Binding(get: { position }, set: { if canSeek { seek($0) } }), in: 0...media.duration, step: 10) {
                    Text(tr("Track position"))
                }
                .accessibilityValue(trf("%@ of %@", timeLabel(position), timeLabel(media.duration)))
                .disabled(!canSeek)
            }
        }
    }

    private func bar(_ position: Double) -> some View {
        GeometryReader { geometry in
            let fraction = media.duration > 0 ? min(1, max(0, position / media.duration)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white.opacity(0.9)).frame(width: geometry.size.width * fraction)
            }
            // Thicker under the pointer when the player can seek, so the bar reads as something to drag.
            .frame(height: dragging != nil ? 7 : (hovering && canSeek ? 6 : 4))
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.2), value: dragging == nil)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard canSeek, geometry.size.width > 0 else { return }
                dragging = min(1, max(0, value.location.x / geometry.size.width)) * media.duration
            }.onEnded { _ in
                if let target = dragging { seek(target) }
                dragging = nil
            })
        }
        .frame(height: 12)
    }
}

private func timeLabel(_ value: Double) -> String {
    guard value.isFinite else { return "–:–" }
    let seconds = Int(min(86_400 * 7, max(0, value)).rounded(.down))
    return seconds >= 3_600 ? String(format: "%d:%02d:%02d", seconds / 3_600, seconds / 60 % 60, seconds % 60)
                            : String(format: "%d:%02d", seconds / 60, seconds % 60)
}

/// Player artwork, already decoded by `MediaProvider` (`artworkImage`).
struct MediaArtwork: View, Equatable {
    let image: NSImage?
    var size: CGFloat = 72
    /// Inside the island, `IslandWorkspace.innerRadius` keeps it concentric; elsewhere a fifth of the size.
    var radius: CGFloat?
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.image === rhs.image && lhs.size == rhs.size && lhs.radius == rhs.radius }
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.43, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.08))
            }
        }.frame(width: size, height: size).clipShape(.rect(cornerRadius: radius ?? size / 5)).accessibilityHidden(true)
    }
}

// MARK: - Calendar

/// The event from its lead time until it ends: what, when, and the way in.
struct EventActivity: View {
    let event: CalendarEntry?
    var body: some View {
        if let event {
            HStack(spacing: 12) {
                Capsule().fill(Color(nsColor: event.calendarColor)).frame(width: 4).padding(.vertical, 6).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title.isEmpty ? tr("Untitled event") : event.title).font(.headline).lineLimit(1)
                    (Text(event.start, format: .dateTime.hour().minute()) + Text(verbatim: " – ") + Text(event.end, format: .dateTime.hour().minute()))
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if let url = event.meetingURL {
                    Link(destination: url) { Label(tr("Join"), systemImage: "video.fill") }
                        .font(.callout.weight(.semibold)).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.green)
                } else {
                    Button(tr("Open Calendar")) { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            ActivityStatus(symbol: "calendar", title: tr("No upcoming events"), detail: nil) { EmptyView() }
        }
    }
}

/// Minutes until the event starts, then the minutes left until it ends (Now for an all-day event); updated four times a minute.
struct EventCountdown: View {
    let event: CalendarEntry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(Self.text(event, at: context.date))
                .monospacedDigit().fixedSize()
                .foregroundStyle(Color(nsColor: event.calendarColor))
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .smooth, value: Self.text(event, at: context.date))
        }
    }
    static func text(_ event: CalendarEntry, at date: Date) -> String {
        func minutes(_ seconds: TimeInterval) -> Int { Int((seconds / 60).rounded(.up)) }
        let toStart = event.start.timeIntervalSince(date), toEnd = event.end.timeIntervalSince(date)
        if toStart > 0 { return trf("in %lld min", minutes(toStart)) }
        if !event.allDay, toEnd > 0 { return trf("%lld min left", minutes(toEnd)) }
        return tr("Now")
    }
}

// MARK: - Weather

struct WeatherActivity: View {
    let provider: WeatherProvider
    var body: some View {
        Group {
            if let forecast = provider.forecast {
                WeatherForecastView(provider: provider, forecast: forecast)
            } else if provider.status == .locating || provider.status == .loading {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(tr("Loading weather…")).font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("Cancel")) { provider.disconnect() }.controlSize(.small).buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .frame(maxHeight: .infinity)
            } else if provider.enabled, let error = provider.error {
                ActivityStatus(symbol: "cloud.slash", title: tr("Weather unavailable"), detail: error) {
                    HStack(spacing: 6) {
                        if !provider.hasLocationAccess { Button(tr("Open Location Settings")) { WeatherProvider.openLocationSettings() } }
                        Button(tr("Try Again")) { provider.connect() }
                    }
                }
            } else {
                ActivityStatus(symbol: "cloud.sun", title: tr("Local weather"), detail: tr("Connect to use your approximate location.")) {
                    Button(tr("Connect Weather")) { provider.connect() }
                }
            }
        }
        .onAppear { provider.refreshOnOpen() }
    }
}

struct WeatherForecastView: View {
    let provider: WeatherProvider
    let forecast: WeatherForecast

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 16) {
                WeatherNow(forecast: forecast).frame(width: 128, alignment: .leading)
                HStack(spacing: 0) {
                    ForEach(Array(forecast.hours.prefix(6).enumerated()), id: \.offset) { index, hour in
                        WeatherColumn(label: index == 0 ? tr("Now") : hourLabel(hour.time),
                                      symbol: hour.condition.symbol(isDay: hour.isDay),
                                      chance: hour.precipitationChance,
                                      value: WeatherText.degrees(hour.temperature),
                                      spoken: hour.condition.title)
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(forecast.days.prefix(5).enumerated()), id: \.offset) { index, day in
                    WeatherDay(label: index == 0 ? tr("Today") : dayLabel(day.date),
                               symbol: day.condition.symbol(isDay: true),
                               high: WeatherText.degrees(day.high), low: WeatherText.degrees(day.low),
                               spoken: day.condition.title)
                }
            }
            .padding(.vertical, 6)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: IslandWorkspace.innerRadius))
            WeatherFooter(provider: provider, fetchedAt: forecast.fetchedAt)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func hourLabel(_ date: Date) -> String {
        date.formatted(Date.FormatStyle.dateTime.hour().locale(CamLanguage.locale))
    }
    private func dayLabel(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).locale(CamLanguage.locale)
        style.timeZone = forecast.timeZone // daily dates are local midnights at the forecast location
        return date.formatted(style)
    }
}

private struct WeatherNow: View {
    let forecast: WeatherForecast
    var body: some View {
        let now = forecast.current
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Image(systemName: now.condition.symbol(isDay: now.isDay)).symbolRenderingMode(.multicolor).font(.title2)
                    .accessibilityHidden(true)
                Text(WeatherText.degrees(now.temperature)).font(.system(size: 30, weight: .medium)).monospacedDigit()
            }
            Text(now.condition.title).font(.caption.weight(.medium)).lineLimit(1)
            if let today = forecast.days.first {
                Text(trf("H:%@ L:%@", WeatherText.degrees(today.high), WeatherText.degrees(today.low)))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WeatherFooter: View {
    let provider: WeatherProvider
    let fetchedAt: Date
    var body: some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let stale = context.date.timeIntervalSince(fetchedAt) > 3_600
                let warning = stale || provider.error != nil
                Label(stale ? tr("Weather may be out of date")
                            : trf("Updated %@", fetchedAt.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: CamLanguage.locale))),
                      systemImage: warning ? "exclamationmark.triangle.fill" : "clock")
                    .foregroundStyle(warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .help(provider.error ?? "")
            }
            Spacer()
            Link(tr("Weather data by Open-Meteo"), destination: WeatherProvider.attributionURL).foregroundStyle(.secondary)
        }
        .font(.caption2)
    }
}

private struct WeatherColumn: View {
    let label: String
    let symbol: String
    let chance: Int?
    let value: String
    let spoken: String

    var body: some View {
        VStack(spacing: 3) {
            Text(label).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 15)).frame(height: 18)
            Text(value).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
            // Apple Weather shows the chance only when it is worth reading.
            Text(chance.map { $0 >= 20 ? "\($0)%" : " " } ?? " ").font(.system(size: 9, weight: .semibold)).foregroundStyle(.cyan)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, spoken, value, chance.flatMap { $0 >= 20 ? trf("%lld%% chance of precipitation", $0) : nil }]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

private struct WeatherDay: View {
    let label: String
    let symbol: String
    let high: String
    let low: String
    let spoken: String
    var body: some View {
        // A column as the hours are: the day, its weather, then high and low.
        VStack(spacing: 3) {
            Text(label).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 15)).frame(height: 18)
            HStack(spacing: 4) {
                Text(high).font(.caption.weight(.medium))
                Text(low).font(.caption).foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, spoken, trf("High %@, low %@", high, low)].joined(separator: ", "))
    }
}

enum WeatherText {
    /// Converted to the unit macOS uses for weather (Language & Region → Temperature).
    static func degrees(_ celsius: Double) -> String {
        let unit = UnitTemperature(forLocale: .current, usage: .weather)
        let value = Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value
        return "\(Int(value.rounded()))°"
    }
}

extension WeatherCondition {
    var title: String {
        switch self {
        case .clear: tr("Clear")
        case .mainlyClear: tr("Mostly Clear")
        case .partlyCloudy: tr("Partly Cloudy")
        case .cloudy: tr("Cloudy")
        case .fog: tr("Fog")
        case .drizzle: tr("Drizzle")
        case .freezingDrizzle: tr("Freezing Drizzle")
        case .rain: tr("Rain")
        case .heavyRain: tr("Heavy Rain")
        case .freezingRain: tr("Freezing Rain")
        case .snow: tr("Snow")
        case .showers: tr("Showers")
        case .snowShowers: tr("Snow Showers")
        case .thunderstorm: tr("Thunderstorms")
        case .hail: tr("Thunderstorms with Hail")
        case .unknown: tr("Unknown")
        }
    }
}

// MARK: - Files

struct FileTrayActivity: View {
    let model: AppModel
    var body: some View {
        if !model.trayAvailable {
            ActivityStatus(symbol: "exclamationmark.triangle", title: tr("File Tray needs attention"),
                           detail: tr("Saved references could not be read. The original store has been preserved.")) { EmptyView() }
        } else if model.trayItems.isEmpty {
            // The drop target: a dashed outline is the platform's own "drop here" cue (Finder, Mail, Xcode).
            ActivityStatus(symbol: "tray.and.arrow.down", title: tr("Drop files here"),
                           detail: tr("Only references are kept. Your originals stay in place.")) {
                Button(tr("Add Files…")) { model.chooseFiles() }
            }
            .padding(.horizontal, 14)
            .overlay {
                RoundedRectangle(cornerRadius: IslandWorkspace.innerRadius).strokeBorder(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .accessibilityHidden(true)
            }
        } else {
            HStack(spacing: 10) {
                TrayStackHandle(model: model).frame(width: 92)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(model.trayItems) { item in FileTile(item: item, model: model) }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }
}

/// A file reference: click to show it in Finder, Delete or the context menu to remove the reference. Files leave the tray
/// together, from the stack.
private struct FileTile: View {
    let item: TrayItem
    let model: AppModel
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button { model.reveal(item) } label: {
            VStack(spacing: 4) {
                Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data))
                    .resizable().frame(width: 40, height: 40)
                Text(item.name).font(.caption2).lineLimit(2).multilineTextAlignment(.center).truncationMode(.middle)
            }
            .frame(width: 76, height: 84, alignment: .top)
            .padding(.top, 4)
            .background(.white.opacity(hovering ? 0.1 : 0), in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { model.removeFile(item) } label: {
                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .gray)
                }
                .buttonStyle(.plain).offset(x: 2, y: -2)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
                .help(tr("Remove reference")).accessibilityHidden(true) // the tile's named action covers it
            }
        }
        .help(item.name)
        .accessibilityLabel(trf("Reveal %@ in Finder", item.name))
        .accessibilityAction(named: tr("Remove Reference")) { model.removeFile(item) }
        .onDeleteCommand { model.removeFile(item) }
        .contextMenu {
            Button(tr("Reveal in Finder")) { model.reveal(item) }
            Button(tr("Remove Reference"), role: .destructive) { model.removeFile(item) }
        }
    }
}

/// The held files as one stack: drag it into a folder to move them all there, or click it to choose the folder.
private struct TrayStackHandle: NSViewRepresentable {
    let model: AppModel
    func makeNSView(context: Context) -> TrayStackView { TrayStackView(model: model) }
    func updateNSView(_ view: TrayStackView, context: Context) { view.update() }
}

private struct TrayStack: View {
    let items: [TrayItem]
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                ForEach(Array(items.prefix(3).enumerated().reversed()), id: \.element.id) { index, item in
                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data))
                        .resizable().frame(width: 44, height: 44)
                        .rotationEffect(.degrees(Double(index) * 9 - 9))
                        .offset(x: CGFloat(index) * 7 - 7)
                }
            }
            .frame(height: 52)
            Text(tr("Drag to a folder")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.06), in: .rect(cornerRadius: IslandWorkspace.innerRadius))
    }
}

/// AppKit owns the drag: SwiftUI drags carry one item, and only an AppKit session can offer Finder just Move.
final class TrayStackView: NSView {
    private let model: AppModel
    private let host: NSHostingView<TrayStack>
    private var pressedAt: NSPoint?

    init(model: AppModel) {
        self.model = model
        host = NSHostingView(rootView: TrayStack(items: model.trayItems))
        super.init(frame: .zero)
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: leadingAnchor), host.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     host.topAnchor.constraint(equalTo: topAnchor), host.bottomAnchor.constraint(equalTo: bottomAnchor)])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        update()
    }
    required init?(coder: NSCoder) { nil }

    func update() {
        host.rootView = TrayStack(items: model.trayItems)
        setAccessibilityLabel(trf("Move %lld items to a folder", model.trayItems.count))
        toolTip = tr("Drag to a folder to move every file there, or click to choose the folder.")
    }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { pressedAt = event.locationInWindow }
    override func mouseUp(with event: NSEvent) {
        guard pressedAt != nil else { return }
        pressedAt = nil
        model.chooseMoveDestination()
    }
    override func accessibilityPerformPress() -> Bool { model.chooseMoveDestination(); return true }
    override func mouseDragged(with event: NSEvent) {
        guard let start = pressedAt, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
        pressedAt = nil
        let held = model.trayItems.compactMap { item in model.resolveFile(item).map { (item: item, url: $0) } }
        guard !held.isEmpty else { return }
        let items = held.enumerated().map { index, entry in
            let item = NSDraggingItem(pasteboardWriter: entry.url as NSURL)
            let step = CGFloat(min(index, 4)) * 4
            item.setDraggingFrame(NSRect(x: bounds.midX - 22 + step, y: bounds.midY - 18 - step, width: 44, height: 44),
                                  contents: NSWorkspace.shared.icon(forFile: entry.url.path))
            return item
        }
        TrayMover.shared.begin(held, model: model)
        beginDraggingSession(with: items, event: event, source: TrayMover.shared)
    }
}

/// The drag's source outlives the island, which may close while the files are on their way.
@MainActor final class TrayMover: NSObject, NSDraggingSource {
    static let shared = TrayMover()
    private var held: [(item: TrayItem, url: URL)] = []
    private weak var model: AppModel?

    func begin(_ held: [(item: TrayItem, url: URL)], model: AppModel) { self.held = held; self.model = model }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .move : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let moved = held
        held = []
        guard !operation.isEmpty, let model else { return }
        // Finder finishes a move after the drop, a copy between disks later still.
        // shortcut: a move still running after 10 s keeps its references; watch the files if that matters.
        Task { @MainActor [weak model] in
            for delay in [0.5, 3, 10] {
                try? await Task.sleep(for: .seconds(delay))
                model?.forgetMoved(moved)
            }
        }
    }
}
