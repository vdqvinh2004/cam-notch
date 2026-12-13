import AppKit
import ApplicationServices
import Observation
import CamNotchCore

@MainActor @Observable
final class HardwareHUDController {
    private(set) var enabled = false
    private(set) var status = tr("Off — system keys unchanged")
    @ObservationIgnored var perform: ((HardwareKey.Action, Double) -> HardwareKeySession.Outcome)?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var session = HardwareKeySession()
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var lockObserver: NSObjectProtocol?

    var accessibilityGranted: Bool { AXIsProcessTrusted() }

    func enable() {
        stop()
        guard AXIsProcessTrusted() else {
            status = tr("Accessibility permission is required. Grant it in System Settings, then explicitly enable again.")
            return
        }
        guard perform != nil else { status = tr("HUD provider is unavailable."); return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            // Source is attached exclusively to the main run loop.
            let consumed = MainActor.assumeIsolated {
                let owner = Unmanaged<HardwareHUDController>.fromOpaque(context).takeUnretainedValue()
                return owner.receive(type: type, event: event)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: 1 << 14,
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            status = tr("Native HUD interception could not start. System keys remain unchanged.")
            return
        }
        self.tap = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        enabled = true
        status = tr("On for this session — disable to return keys to the system")
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.stop(reason: tr("HUD stopped for sleep or session change. Enable again when ready.")) }
            })
        }
        lockObserver = DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.stop(reason: tr("HUD stopped on screen lock. Enable again after unlocking.")) }
        }
    }

    func stop(reason: String = tr("Off — system keys unchanged")) {
        enabled = false
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        session.reset()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        if let lockObserver { DistributedNotificationCenter.default().removeObserver(lockObserver) }
        lockObserver = nil
        status = reason
    }

    private func receive(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop(reason: tr("HUD stopped after tap disable/timeout. System keys restored; enable again to retry."))
            return false
        }
        guard enabled, AXIsProcessTrusted() else {
            stop(reason: tr("HUD stopped because Accessibility permission is unavailable."))
            return false
        }
        guard type.rawValue == 14, let native = NSEvent(cgEvent: event),
              let key = HardwareKey.decode(subtype: Int(native.subtype.rawValue), data: native.data1) else {
            return false
        }
        let flags = native.modifierFlags.intersection([.command, .control, .shift, .option])
        let supported = flags.isEmpty || (flags == [.shift, .option] && key.action != .mute)
        let step = flags == [.shift, .option] ? 1.0 / 64 : 1.0 / 16
        var uncertain = false
        let consumed = session.consume(key, modifiersSupported: supported) { [perform] in
            let result = perform?(key.action, step) ?? .passThrough
            if case .uncertain = result { uncertain = true }
            return result
        }
        if uncertain { stop(reason: tr("HUD stopped after an uncertain device write. Check system controls before retrying.")) }
        return consumed
    }
}
