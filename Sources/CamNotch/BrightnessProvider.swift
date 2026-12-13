import AppKit
import Observation
import CamNotchCore

/// Private DisplayServices ABI is confined here; unsupported displays stay read-only.
@MainActor @Observable
final class BrightnessProvider {
    private(set) var value: Double?
    private(set) var writable = false
    private(set) var error: String?
    @ObservationIgnored var changed: ((Double, Double) -> Void)?
    @ObservationIgnored private var started = false
    /// Fallback while no built-in display reports changes (lid closed, unsupported): a slow poll.
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var registered: CGDirectDisplayID?
    /// The C callback carries no context; one provider listens at a time.
    private static weak var listener: BrightnessProvider?
    @ObservationIgnored private var sleeping = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var displayID: CGDirectDisplayID?
    @ObservationIgnored private var displayUUID: String?
    @ObservationIgnored private var handle: UnsafeMutableRawPointer?
    private typealias Getter = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (UInt32, Float) -> Int32
    private typealias Register = @convention(c) (UInt32, UInt32, CFNotificationCallback) -> Int32
    private typealias Unregister = @convention(c) (UInt32, UInt32) -> Int32
    @ObservationIgnored private var getBrightness: Getter?
    @ObservationIgnored private var setBrightness: Setter?

    func start() {
        guard !started else { return }
        started = true
        refresh() // First sample is a baseline, not a change notification.
        listen()
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.sleeping = true
                    self?.value = nil
                    self?.writable = false
                }
            })
        }
        // Displays added, removed or rearranged (lid opened or closed while awake): find the built-in display again.
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.sleeping else { return }
                self.refresh()
                self.listen()
            }
        })
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.sleeping = false
                    self.refresh()
                    self.listen() // re-register: the display may have gone away while asleep
                }
            })
        }
    }

    /// DisplayServices reports every brightness change (keys, Control Center, auto-brightness) for the built-in display,
    /// so nothing polls while it does.
    private func listen() {
        unlisten()
        guard let handle, let display = displayID,
              let register = dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications").map({ unsafeBitCast($0, to: Register.self) }),
              register(display, display, { _, _, _, _, _ in
                  DispatchQueue.main.async { MainActor.assumeIsolated { BrightnessProvider.listener?.notified() } }
              }) == 0 else {
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    guard let self else { return }
                    if !self.sleeping { self.refresh() }
                    if self.displayID != nil { self.listen(); return } // a display that can report appeared
                }
            }
            return
        }
        registered = display
        Self.listener = self
    }

    @ObservationIgnored private var refreshQueued = false
    /// Auto-brightness can report many steps a second; one read per main-queue turn is enough.
    private func notified() {
        guard !refreshQueued else { return }
        refreshQueued = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshQueued = false
                if !self.sleeping { self.refresh() }
            }
        }
    }

    private func unlisten() {
        polling?.cancel(); polling = nil
        if let display = registered, let handle,
           let unregister = dlsym(handle, "DisplayServicesUnregisterForBrightnessChangeNotifications").map({ unsafeBitCast($0, to: Unregister.self) }) {
            _ = unregister(display, display)
        }
        registered = nil
        if Self.listener === self { Self.listener = nil }
    }

    func refresh() {
        let previous = value
        let previousDisplay = displayUUID
        defer {
            if previousDisplay == displayUUID, let previous, let value,
               abs(value - previous) >= 0.002 { changed?(previous, value) }
        }
        value = nil
        writable = false
        displayID = nil
        displayUUID = nil
        error = nil
        if handle == nil {
            handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_LOCAL)
            if let handle {
                if let symbol = dlsym(handle, "DisplayServicesGetBrightness") { getBrightness = unsafeBitCast(symbol, to: Getter.self) }
                if let symbol = dlsym(handle, "DisplayServicesSetBrightness") { setBrightness = unsafeBitCast(symbol, to: Setter.self) }
            }
        }
        guard let choice = DisplayChoice.current().first(where: \.builtIn),
              let id = choice.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
              let getBrightness else {
            error = tr("Brightness control is unavailable. External displays are not supported by this provider.")
            return
        }
        var raw: Float = 0
        guard getBrightness(id, &raw) == 0, VolumeScalar.validated(Double(raw)) != nil else {
            error = tr("This display did not provide a supported brightness value. Use the system controls.")
            return
        }
        displayID = id
        displayUUID = choice.id
        value = Double(raw)
        writable = setBrightness != nil
    }

    func setValue(_ requested: Double) {
        guard let scalar = VolumeScalar.validated(requested), writable,
              let id = displayID, let uuid = displayUUID, let setBrightness,
              DisplayChoice.current().contains(where: {
                  $0.builtIn && $0.id == uuid && ($0.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == id
              }) else { return }
        let status = setBrightness(id, scalar)
        refresh()
        if status != 0 { error = trf("Brightness could not be changed (%lld). Check the system controls before retrying.", Int(status)) }
    }

    func stop() {
        unlisten()
        started = false
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        sleeping = false
        getBrightness = nil
        setBrightness = nil
        if let handle { dlclose(handle) }
        handle = nil
        value = nil
        writable = false
        displayID = nil
        displayUUID = nil
    }
}
