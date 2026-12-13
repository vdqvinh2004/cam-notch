import AppKit
import CoreAudio
import CoreMediaIO
import Observation
import CamNotchCore

/// What the menu bar's privacy indicators show: apps holding the microphone, the camera, and screen capture.
struct CaptureState: Equatable, Sendable {
    var microphone: [String] = [] // owning app bundle identifiers
    var camera = false
    var screen = false
}

@MainActor @Observable
final class CaptureProvider {
    private(set) var state = CaptureState()
    /// The calling app and when its call was first seen.
    private(set) var call: (app: String, since: Date)?
    private(set) var screenSince: Date?
    private(set) var captureSince: Date?
    @ObservationIgnored private var reading = false
    @ObservationIgnored private var again = false
    /// Bumped by `reset`, so a read already under way cannot bring old state back after monitoring stops.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var listener: CaptureListener?
    /// Where a running call's or capture's start is kept across restarts (`CaptureResume`); nil keeps nothing.
    @ObservationIgnored private let defaults: UserDefaults?
    /// The records of the last run, for the first sighting after launch only.
    @ObservationIgnored private var resumable: [CaptureResume]
    private static let resumeKey = "capture.resume.v1"

    init(resume defaults: UserDefaults? = nil) {
        self.defaults = defaults
        resumable = defaults?.data(forKey: Self.resumeKey).flatMap { try? JSONDecoder().decode([CaptureResume].self, from: $0) } ?? []
    }

    /// Microphone and camera report starting and stopping, so they are read only when one does. The screen-recording
    /// indicator has no notification; `refreshScreen` checks it from the app's tick.
    func listen() {
        guard listener == nil else { return }
        listener = CaptureListener { [weak self] in Task { @MainActor in self?.refresh() } }
        refresh()
    }

    func stopListening() { listener?.stop(); listener = nil }

    func refreshScreen() {
        #if CAMNOTCH_QA
        if Self.qaFrozen { return }
        #endif
        let screen = Self.screenWatched()
        guard screen != state.screen, !reading else { return }
        var next = state; next.screen = screen
        apply(next)
    }

    /// Reading runs off the main thread because each property is an IPC round trip.
    func refresh() {
        #if CAMNOTCH_QA
        if Self.qaFrozen { return }
        #endif
        guard !reading else { again = true; return }
        reading = true
        let own = ProcessInfo.processInfo.processIdentifier
        let started = generation
        Task.detached(priority: .utility) { [weak self] in
            let next = Self.read(excluding: own)
            await self?.finishRead(next, started: started)
        }
    }

    private func finishRead(_ next: CaptureState, started: Int) {
        guard started == generation else { return }
        apply(next)
    }

    /// Stopping monitoring (or quitting) is not the call ending: the saved start stays for the next run.
    func reset() { generation += 1; again = false; stopListening(); apply(CaptureState(), persist: false) }

    func apply(_ next: CaptureState, at now: Date = Date(), persist: Bool = true) {
        reading = false
        if again { again = false; refresh() } // a change arrived while reading
        guard next != state else { return }
        let app = next.microphone.first(where: CaptureApps.isCall)
        if app != call?.app { call = app.map { ($0, CaptureResume.since("call:" + $0, now: now, saved: resumable)) } }
        if next.screen != state.screen { screenSince = next.screen ? now : nil }
        let capturing = !next.microphone.isEmpty || next.camera
        if capturing != (!state.microphone.isEmpty || state.camera) {
            captureSince = capturing ? CaptureResume.since("capture", now: now, saved: resumable) : nil
        }
        state = next
        resumable = []
        if persist { heartbeat(at: now) }
    }

    /// Saves what is running and that it was still running at `now`; the app calls it every minute and before quitting.
    func heartbeat(at now: Date = Date()) {
        guard let defaults else { return }
        var records: [CaptureResume] = []
        if let call { records.append(CaptureResume(key: "call:" + call.app, since: call.since, seen: now)) }
        if let captureSince { records.append(CaptureResume(key: "capture", since: captureSince, seen: now)) }
        if records.isEmpty { defaults.removeObject(forKey: Self.resumeKey) }
        else if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.resumeKey) }
    }

    nonisolated private static func read(excluding own: pid_t) -> CaptureState {
        CaptureState(microphone: CaptureApps.owners(of: microphoneClients(excluding: own)), camera: cameraRunning(), screen: screenWatched())
    }

    nonisolated private static func microphoneClients(excluding own: pid_t) -> [String] {
        func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T) -> T {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var result = fallback, size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &result) == noErr ? result : fallback
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return [] }
        return processes.compactMap { process in
            guard value(process, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0,
                  value(process, kAudioProcessPropertyPID, pid_t(-1)) != own else { return nil }
            // shortcut: tools without a bundle (command-line recorders) are not shown; resolve by PID if owners ask.
            let bundle: CFString = value(process, kAudioProcessPropertyBundleID, "" as CFString)
            return bundle as String
        }
    }

    nonisolated private static func cameraRunning() -> Bool {
        func address(_ selector: Int) -> CMIOObjectPropertyAddress {
            CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        }
        var list = address(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(system, &list, 0, nil, size, &used, &devices) == noErr else { return false }
        return devices.contains { device in
            var running = address(kCMIODevicePropertyDeviceIsRunningSomewhere)
            var value: UInt32 = 0, read: UInt32 = 0
            return CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &read, &value) == noErr && value != 0
        }
    }

    // Private SkyLight call behind the purple screen-recording indicator; absent on a future macOS it simply reports false.
    nonisolated(unsafe) private static let screenWatcher: (@convention(c) () -> Bool)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(handle, "SLSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
    }()
    nonisolated private static func screenWatched() -> Bool { screenWatcher?() ?? false }
}

/// Fires when any input device starts or stops capturing (some app opened or closed a microphone or camera) and when
/// devices come and go. Listeners stay on devices that disappear; a gone device never fires.
private final class CaptureListener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.camnotch.capture")
    private let changed: @Sendable () -> Void
    private var audio: [AudioObjectID] = []
    private var cameras: [CMIOObjectID] = []
    private var stopped = false
    private lazy var audioBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.fire() }
    private lazy var cameraBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.fire() }
    private lazy var audioDevicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach(); self?.fire() }
    private lazy var cameraDevicesBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.attach(); self?.fire() }

    private static func audioAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private static func cameraAddress(_ selector: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    init(changed: @escaping @Sendable () -> Void) {
        self.changed = changed
        queue.sync {
            var devices = Self.audioAddress(kAudioHardwarePropertyDevices)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, queue, audioDevicesBlock)
            var processes = Self.audioAddress(kAudioHardwarePropertyProcessObjectList) // a second app joining a running mic
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processes, queue, audioBlock)
            var cameraDevices = Self.cameraAddress(kCMIOHardwarePropertyDevices)
            CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cameraDevices, queue, cameraDevicesBlock)
            attach()
        }
    }

    private func fire() { if !stopped { changed() } }

    /// On `queue`: listens on devices not yet listened to.
    private func attach() {
        guard !stopped else { return }
        var running = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
        for device in Self.audioDevices() where !audio.contains(device) {
            if AudioObjectAddPropertyListenerBlock(device, &running, queue, audioBlock) == noErr { audio.append(device) }
        }
        var cameraRunning = Self.cameraAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
        for device in Self.cameraDevices() where !cameras.contains(device) {
            if CMIOObjectAddPropertyListenerBlock(device, &cameraRunning, queue, cameraBlock) == noErr { cameras.append(device) }
        }
    }

    func stop() {
        queue.sync {
            stopped = true
            var devices = Self.audioAddress(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, queue, audioDevicesBlock)
            var processes = Self.audioAddress(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &processes, queue, audioBlock)
            var cameraDevices = Self.cameraAddress(kCMIOHardwarePropertyDevices)
            CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cameraDevices, queue, cameraDevicesBlock)
            var running = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
            for device in audio { AudioObjectRemovePropertyListenerBlock(device, &running, queue, audioBlock) }
            var cameraRunning = Self.cameraAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
            for device in cameras { CMIOObjectRemovePropertyListenerBlock(device, &cameraRunning, queue, cameraBlock) }
            audio = []; cameras = []
        }
    }

    private static func audioDevices() -> [AudioObjectID] {
        var address = audioAddress(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr ? ids : []
    }
    private static func cameraDevices() -> [CMIOObjectID] {
        var address = cameraAddress(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        return CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == noErr ? ids : []
    }
}

enum AppIdentity {
    static func url(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    static func name(_ bundleID: String) -> String? {
        url(bundleID).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }
    static func icon(_ bundleID: String) -> NSImage? { url(bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) } }
    static func activate(_ bundleID: String) {
        guard let url = url(bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

#if CAMNOTCH_QA
extension CaptureProvider {
    /// QA builds only: the staged state stays; the devices are not read.
    static var qaFrozen = false
}
#endif
