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
    /// FaceTime in front while the camera runs: a video call placed and ringing (FaceTime takes the microphone only when
    /// the call is answered, seen on macOS 27). shortcut: FaceTime's own camera preview with no call also counts; read
    /// FaceTime's call window instead if that shows up.
    var calling: String?
}

@MainActor @Observable
final class CaptureProvider {
    private(set) var state = CaptureState()
    /// The calling app and when its call was first seen.
    private(set) var call: (app: String, since: Date)?
    /// What FaceTime's call item says about the call (`CallClockReader`); nil until read, and for other apps.
    private(set) var callReading: CallClockReader.Reading?
    /// The app the call is in: Phone for audio calls and calls through the iPhone, else the app holding the microphone.
    var callApp: String? { callReading?.source ?? call?.app }
    /// The app whose mark the call shows: Phone for a call through the iPhone, else the calling app (FaceTime for audio).
    var callMark: String? { callReading?.kind == .phone ? callReading?.source : call?.app }
    /// Placed but not answered: a video call before FaceTime takes the microphone, or a call whose item names it but shows
    /// no time yet.
    var callRinging: Bool { call != nil && (!callAnswered || callReading?.ringing == true) }
    /// The call has held the microphone; until then it is a video call ringing (`CaptureState.calling`).
    @ObservationIgnored private var callAnswered = false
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
    /// Calls and captures that just stopped, kept a moment in case they resume (`CaptureResume.interruption`).
    @ObservationIgnored private var stopped: [CaptureResume] = []
    @ObservationIgnored private var readingClock = false
    /// Off when nothing shows screen recording: the indicator is then never read, and what was seen is dropped at once so
    /// turning it back on cannot bring old state back.
    @ObservationIgnored var watchesScreen = true {
        didSet {
            guard watchesScreen != oldValue else { return }
            screenSession += 1
            if !watchesScreen, state.screen { state.screen = false; screenSince = nil }
        }
    }
    /// Bumped each time `watchesScreen` changes, so a read begun in an earlier on or off spell cannot set the screen.
    @ObservationIgnored private var screenSession = 0
    /// The system reads, replaced by tests: the screen-recording indicator, and the microphone, camera and calling app.
    @ObservationIgnored var screenReader: @Sendable () -> Bool = { CaptureProvider.screenWatched() }
    @ObservationIgnored var deviceReader: @Sendable (_ excluding: pid_t) -> CaptureState = { CaptureProvider.read(excluding: $0) }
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
        guard watchesScreen else { return }
        let screen = screenReader()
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
        let started = generation, session = screenSession
        let devices = deviceReader, screen = watchesScreen ? screenReader : nil
        Task.detached(priority: .utility) { [weak self] in
            var next = devices(own)
            next.screen = screen?() ?? false
            await self?.finishRead(next, started: started, session: session)
        }
    }

    private func finishRead(_ next: CaptureState, started: Int, session: Int) {
        guard started == generation else { return }
        var next = next
        // Screen turned off (or off and on) while this read was under way: keep the devices, not its screen sample.
        if session != screenSession || !watchesScreen { next.screen = state.screen }
        apply(next)
    }

    /// Stopping monitoring (or quitting) is not the call ending: the saved start stays for the next run.
    func reset() { generation += 1; again = false; stopListening(); apply(CaptureState(), persist: false); stopped = [] }

    func apply(_ next: CaptureState, at now: Date = Date(), persist: Bool = true) {
        reading = false
        if again { again = false; refresh() } // a change arrived while reading
        guard next != state else { return }
        stopped.removeAll { now.timeIntervalSince($0.seen) > CaptureResume.interruption }
        func stop(_ key: String, since: Date) {
            stopped.removeAll { $0.key == key }
            stopped.append(CaptureResume(key: key, since: since, seen: now))
        }
        func start(_ key: String) -> Date {
            let resumed = CaptureResume.since(key, now: now, saved: stopped, gap: CaptureResume.interruption)
            return resumed < now ? resumed : CaptureResume.since(key, now: now, saved: resumable)
        }
        let app = next.microphone.first(where: CaptureApps.isCall) ?? next.calling
        if app != call?.app {
            if let call { stop("call:" + call.app, since: call.since) }
            call = app.map { ($0, start("call:" + $0)) }
            callReading = nil
            callAnswered = app.map(next.microphone.contains) ?? false
            if call != nil { readCallClock() } // ringing or answered: tell at once, not at the next tick
        } else if let app, !callAnswered, next.microphone.contains(app) {
            call = (app, now) // answered: the time runs from now, not from when it began ringing
            callAnswered = true
            readCallClock()
        }
        if next.screen != state.screen { screenSince = next.screen ? now : nil }
        let capturing = !next.microphone.isEmpty || next.camera
        if capturing != (!state.microphone.isEmpty || state.camera) {
            if !capturing, let captureSince { stop("capture", since: captureSince) }
            captureSince = capturing ? start("capture") : nil
        }
        state = next
        resumable = []
        if persist { heartbeat(at: now) }
    }

    /// Sets the call's start from the time its app shows (`CallClockReader`), which counts from when the call connected.
    func readCallClock() {
        guard let call, !readingClock, !CallClockReader.sources(for: call.app).isEmpty else { return }
        readingClock = true
        let app = call.app
        Task.detached(priority: .utility) { [weak self] in
            let reading = CallClockReader.read(for: app)
            await self?.finishClock(app: app, reading: reading, at: Date())
        }
    }

    func finishClock(app: String, reading: CallClockReader.Reading?, at now: Date) {
        readingClock = false
        guard let call, call.app == app else { return }
        // A moment without the item (the call ending, a slow read) keeps what was last read.
        if let reading, reading != callReading { callReading = reading }
        guard let elapsed = reading?.elapsed else { return }
        let since = now.addingTimeInterval(-elapsed)
        // The shown time drops the fraction of a second: only a real difference moves the start.
        guard abs(since.timeIntervalSince(call.since)) > 1.5 else { return }
        self.call = (app, since)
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
        let camera = cameraRunning()
        let facing = camera && NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.FaceTime").contains(where: \.isActive)
        return CaptureState(microphone: CaptureApps.owners(of: microphoneClients(excluding: own)), camera: camera,
                            calling: facing ? "com.apple.FaceTime" : nil)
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
