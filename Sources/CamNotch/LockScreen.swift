import AppKit
import CamKit
import CamNotchCore
import IOKit.pwr_mgt
import SwiftUI

/// A window space above the lock screen, from the private SkyLight framework (how notch apps show widgets there). Every
/// symbol is looked up at run time: when one is missing on a macOS version, the lock screen feature is unavailable and
/// nothing else changes. CamNotch never locks or unlocks the Mac and never draws over the login controls.
@MainActor
private final class SkyLightSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    // Treated as returning nothing: on macOS 27 they leave unrelated values (3) in the return register.
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Void
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void

    private struct Symbols {
        let connection: MainConnection, create: Create, setLevel: SetLevel, show: ShowSpaces, hide: ShowSpaces
        let destroy: Destroy, add: AddWindows
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func load<T>(_ name: String, _: T.Type) -> T? { dlsym(handle, name).map { unsafeBitCast($0, to: T.self) } }
        guard let connection = load("SLSMainConnectionID", MainConnection.self), let create = load("SLSSpaceCreate", Create.self),
              let setLevel = load("SLSSpaceSetAbsoluteLevel", SetLevel.self), let show = load("SLSShowSpaces", ShowSpaces.self),
              let hide = load("SLSHideSpaces", ShowSpaces.self), let destroy = load("SLSSpaceDestroy", Destroy.self),
              let add = load("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else { return nil }
        return Symbols(connection: connection, create: create, setLevel: setLevel, show: show, hide: hide, destroy: destroy, add: add)
    }()

    static var available: Bool { symbols != nil }

    // shortcut: level 400 is the value public notch projects use above the lock screen; confirm on each new macOS.
    private static let level: Int32 = 400
    private let symbols: Symbols
    private let connection: Int32
    private let id: UInt64

    init?() {
        guard let symbols = Self.symbols else { return nil }
        let connection = symbols.connection()
        let id = symbols.create(connection, 1, nil)
        guard id != 0 else { return nil }
        self.symbols = symbols; self.connection = connection; self.id = id
        _ = symbols.setLevel(connection, id, Self.level)
        symbols.show(connection, [NSNumber(value: id)] as CFArray)
    }

    func add(_ window: NSWindow) {
        symbols.add(connection, id, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }

    func destroy() {
        symbols.hide(connection, [NSNumber(value: id)] as CFArray)
        symbols.destroy(connection, id)
    }
}

private final class LockScreenPanel: NSPanel {
    // Keyboard input stays with the login controls.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Shows the lock screen widgets while the Mac is locked (or for a short preview) and keeps the display on after
/// locking when asked. Unlocking, turning widgets off or quitting closes the window and releases the display.
@MainActor
final class LockScreenController {
    static var available: Bool { SkyLightSpace.available }
    private let model: AppModel
    private var panel: LockScreenPanel?
    private var space: SkyLightSpace?
    private var previewTask: Task<Void, Never>?
    private var assertion = IOPMAssertionID(0)
    private var keepAwakeTask: Task<Void, Never>?
    private var keepAwakeExpired = false
    private var stopped = false
    private(set) var previewing = false
    var keepingAwake: Bool { assertion != 0 }

    init(model: AppModel) {
        self.model = model
        observe()
    }

    private func observe() {
        guard !stopped else { return }
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observe() }
        }
    }

    func preview(seconds: Double = 8) {
        previewTask?.cancel()
        previewing = true
        update()
        previewTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.previewing = false
            self?.update()
        }
    }

    func update() {
        guard !stopped else { return }
        let preferences = model.lockScreen
        if !model.screenLocked { keepAwakeExpired = false }
        setKeepAwake(model.screenLocked && preferences.keepAwake && !keepAwakeExpired, minutes: preferences.keepAwakeMinutes)
        if (model.screenLocked || previewing) && preferences.widgets && Self.available { show(preferences) } else { hide() }
    }

    private func show(_ preferences: LockScreenPreferences) {
        guard let screen = NSScreen.screens.first else { hide(); return }
        let size = CGSize(width: 400, height: 340)
        // Below the clock, above the login controls; the offset moves it within that band.
        let top = screen.frame.maxY - screen.frame.height * 0.3 - CGFloat(preferences.offset)
        let frame = CGRect(x: screen.frame.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
        if let panel {
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            return
        }
        let panel = LockScreenPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.canBecomeVisibleWithoutLogin = true
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.title = "CamNotch — Lock Screen"
        let host = NSHostingView(rootView: LockScreenWidgets(model: model))
        host.sizingOptions = [] // The panel keeps its centred frame; the content is top-aligned inside it.
        panel.contentView = host
        panel.orderFrontRegardless()
        guard let space = SkyLightSpace() else {
            panel.close() // Outside the lock screen space the window would only show after unlocking.
            return
        }
        space.add(panel)
        self.panel = panel
        self.space = space
    }

    private func hide() {
        // Closing drops the SwiftUI content, so nothing from the lock screen stays in memory.
        panel?.orderOut(nil); panel?.contentView = nil; panel?.close(); panel = nil
        space?.destroy(); space = nil
    }

    private func setKeepAwake(_ on: Bool, minutes: Int) {
        if on, assertion == 0 {
            var id = IOPMAssertionID(0)
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                              "CamNotch keeps the lock screen on" as CFString, &id) == kIOReturnSuccess else { return }
            assertion = id
            keepAwakeTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(Double(minutes) * 60)) } catch { return }
                self?.keepAwakeExpired = true
                self?.update()
            }
        } else if !on, assertion != 0 {
            keepAwakeTask?.cancel(); keepAwakeTask = nil
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }

    func stop() {
        previewTask?.cancel(); previewTask = nil; previewing = false
        setKeepAwake(false, minutes: 0)
        hide()
        stopped = true
    }
}

/// The lock screen content: a row of small status items and the player, in the lock screen's light-on-dark style.
struct LockScreenWidgets: View {
    let model: AppModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let preferences = model.lockScreen
        let media = model.media.snapshot
        VStack(spacing: 12) {
            let items = statusItems(preferences)
            if !items.isEmpty {
                HStack(spacing: 16) {
                    ForEach(items) { item in
                        Label(item.text, systemImage: item.symbol).labelStyle(.titleAndIcon).lineLimit(1)
                            .accessibilityLabel(item.spoken)
                    }
                }
                .font(.callout.weight(.medium)).monospacedDigit()
                .padding(.horizontal, 16).padding(.vertical, 9)
                .modifier(LockCard(style: preferences.mediaStyle, radius: 20, solid: reduceTransparency))
            }
            if preferences.showsMedia(hasTrack: model.media.status == .ready, playing: media.playing,
                                      pausedSince: model.media.pausedSince, now: model.minute) {
                LockScreenPlayer(model: model, showsVolume: preferences.volumeControl)
                    .modifier(LockCard(style: preferences.mediaStyle, radius: 26, solid: reduceTransparency))
            }
        }
        .frame(width: 380)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private struct Item: Identifiable {
        let id: String, symbol: String, text: String, spoken: String
    }

    private func statusItems(_ preferences: LockScreenPreferences) -> [Item] {
        guard preferences.widgets else { return [] }
        var items: [Item] = []
        if preferences.battery, let percent = model.battery.percentage {
            let symbol = model.battery.charging ? "battery.100percent.bolt" : "battery.\(min(100, percent / 25 * 25))percent"
            items.append(Item(id: "battery", symbol: symbol, text: "\(percent)%", spoken: trf("Battery %lld%%", percent)))
        }
        if preferences.connectivity {
            for device in model.connectivity.devices.prefix(2) {
                let levels = [device.battery.single, device.battery.left, device.battery.right].compactMap { $0 }
                guard let level = levels.min() else { continue }
                items.append(Item(id: "device-\(device.id)", symbol: device.appearance == .headphones ? "headphones" : "dot.radiowaves.left.and.right",
                                  text: "\(level)%", spoken: trf("%@ battery %lld%%", device.name, level)))
            }
        }
        if preferences.focus, let focus = model.focus.snapshot, focus.active {
            let name = focus.name ?? tr("Focus")
            items.append(Item(id: "focus", symbol: "moon.fill", text: name, spoken: name))
        }
        if preferences.weather, let current = model.weather.forecast?.current {
            let degrees = WeatherText.degrees(current.temperature)
            items.append(Item(id: "weather", symbol: current.condition.symbol(isDay: current.isDay), text: degrees,
                              spoken: "\(current.condition.title), \(degrees)"))
        }
        if preferences.calendar, model.calendar.authorized,
           let event = model.calendar.entries.first(where: { !$0.allDay && $0.end > model.minute }) {
            let time = event.start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: CamLanguage.locale))
            items.append(Item(id: "event", symbol: "calendar", text: "\(time) \(event.title)", spoken: "\(event.title), \(time)"))
        }
        return items
    }
}

private struct LockScreenPlayer: View {
    let model: AppModel
    let showsVolume: Bool

    var body: some View {
        let provider = model.media
        let media = provider.snapshot
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                MediaArtwork(image: provider.artworkImage, size: 56).equatable()
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.title).font(.headline).lineLimit(1)
                    if !media.artist.isEmpty { Text(media.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            if media.duration > 0 {
                MediaScrubber(media: media, canSeek: media.supports(.seek)) { provider.seek(to: $0) }
            }
            HStack(spacing: 34) {
                MediaButton(symbol: "backward.fill", label: tr("Previous track")) { provider.send(.previousTrack) }
                    .disabled(!media.supports(.previousTrack))
                MediaButton(symbol: media.playing ? "pause.fill" : "play.fill", label: media.playing ? tr("Pause") : tr("Play"), large: true) {
                    provider.send(.togglePlayPause)
                }
                MediaButton(symbol: "forward.fill", label: tr("Next track")) { provider.send(.nextTrack) }
                    .disabled(!media.supports(.nextTrack))
            }
            if showsVolume, model.audio.state.canSetVolume, let volume = model.audio.state.volume {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    Slider(value: Binding(get: { Double(model.audio.state.volume ?? volume) }, set: { model.audio.setVolume($0) }), in: 0...1) {
                        Text(tr("Volume"))
                    }
                    .controlSize(.small)
                    Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
        }
        .padding(16)
    }
}

/// Glass or See-through (clear glass), as in the lock screen's own widgets; solid when Reduce Transparency is on.
private struct LockCard: ViewModifier {
    let style: LockScreenPreferences.MediaStyle
    let radius: CGFloat
    let solid: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if solid {
            content.background(Color.black.opacity(0.82), in: shape)
        } else if #available(macOS 26, *) {
            content.glassEffect(style == .glass ? .regular : .clear, in: shape)
        } else {
            content.background(style == .glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.black.opacity(0.2)), in: shape)
        }
    }
}
