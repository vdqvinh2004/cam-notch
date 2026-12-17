import AppKit
import Observation
import IOKit.ps
import CamNotchCore

struct Preferences: Codable, Equatable {
    var expandOnHover = true
    var displayMode = "main"
    var batteryAlerts = true
    var swipeGestures = true
    var hideInFullScreen = true
    /// The closed island's leading wing shows the mark alone, without the name.
    var compactIsland = false
    var callActivity = true
    var captureActivity = true
    var screenActivity = true
    var transferActivity = true
    var mediaActivity = true
    var eventActivity = true

    init() {}

    /// Settings saved by an earlier version lack newer keys: keep what they have instead of resetting everything.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Preferences()
        func value<T: Decodable>(_ key: CodingKeys, _ defaultValue: T) -> T {
            ((try? values.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? defaultValue
        }
        expandOnHover = value(.expandOnHover, fallback.expandOnHover)
        displayMode = value(.displayMode, fallback.displayMode)
        batteryAlerts = value(.batteryAlerts, fallback.batteryAlerts)
        swipeGestures = value(.swipeGestures, fallback.swipeGestures)
        hideInFullScreen = value(.hideInFullScreen, fallback.hideInFullScreen)
        compactIsland = value(.compactIsland, fallback.compactIsland)
        callActivity = value(.callActivity, fallback.callActivity)
        captureActivity = value(.captureActivity, fallback.captureActivity)
        screenActivity = value(.screenActivity, fallback.screenActivity)
        transferActivity = value(.transferActivity, fallback.transferActivity)
        mediaActivity = value(.mediaActivity, fallback.mediaActivity)
        eventActivity = value(.eventActivity, fallback.eventActivity)
    }
}

struct BatterySnapshot: Equatable {
    var percentage: Int?
    var charging = false
    var onAC = false
    var lowPower = false
    /// macOS's own low-battery warning (`IOPSGetBatteryWarningLevel`): early at about 20 minutes left, final at 10.
    var warning = false
    var remainingSeconds: TimeInterval?

    static func validatedRemaining(_ estimate: TimeInterval, onAC: Bool) -> TimeInterval? {
        guard !onAC, estimate.isFinite, estimate > 0, estimate <= 31_536_000 else { return nil }
        return estimate
    }
}

@MainActor @Observable
final class AppModel {
    var preferences: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: "preferences.v1") }
            if oldValue.displayMode != preferences.displayMode {
                configurationChanged?()
            }
            if oldValue.batteryAlerts != preferences.batteryAlerts {
                applyBatterySnapshot(battery, at: Date())
            }
            if oldValue.transferActivity != preferences.transferActivity, task != nil {
                if preferences.transferActivity { transfers.start() } else { transfers.stop() }
            }
            capture.watchesScreen = preferences.screenActivity
            if !watchesCapture { capture.reset() }
        }
    }
    var noticePreferences = NoticePreferences() {
        didSet {
            if let data = try? JSONEncoder().encode(noticePreferences) { defaults.set(data, forKey: "notices.v1") }
            notices.configure(noticePreferences)
            calendarMilestones.reset(); hourlyAlerts.reset()
            if !noticePreferences.powerNotices {
                peripheralAlerts.reset()
                notices.dismiss(kind: .peripheralBattery)
                peripheralNoticeDeviceIDs.removeAll()
            }
        }
    }
    private(set) var noticesSuspended = false
    var lockScreen = LockScreenPreferences() {
        didSet { if let data = try? JSONEncoder().encode(lockScreen) { defaults.set(data, forKey: "lockscreen.v1") } }
    }
    /// From the session's state at start, then the system's lock and unlock broadcasts.
    private(set) var screenLocked = false
    let media = MediaProvider()
    let audio = AudioProvider()
    let calendar: CalendarProvider
    let weather: WeatherProvider
    let focus = FocusProvider()
    let brightness = BrightnessProvider()
    let connectivity: ConnectivityProvider
    let hardwareHUD = HardwareHUDController()
    let capture: CaptureProvider
    let transfers = TransferProvider()
    private var watchesCapture: Bool { preferences.callActivity || preferences.captureActivity || preferences.screenActivity }
    var soundNoticesEnabled = true {
        didSet { defaults.set(soundNoticesEnabled, forKey: "sound.notices.enabled") }
    }
    var brightnessNoticesEnabled = true {
        didSet {
            defaults.set(brightnessNoticesEnabled, forKey: "brightness.notices.enabled")
            if task != nil {
                if brightnessNoticesEnabled { brightness.start() } else { brightness.stop() }
            }
        }
    }
    var calendarAlertsEnabled = false {
        didSet {
            defaults.set(calendarAlertsEnabled, forKey: "calendar.alerts.enabled")
            calendarMilestones.reset()
        }
    }
    private(set) var battery = BatterySnapshot()
    private(set) var trayItems: [TrayItem] = []
    private(set) var trayAvailable = true
    @ObservationIgnored var now = Date() // read only by the tick; views use `minute`
    /// Changes once a minute, so views that only need minute precision do not redraw every second.
    private(set) var minute = Date()
    var notices = NoticeState()
    var error: String?
    @ObservationIgnored var configurationChanged: (() -> Void)?
    @ObservationIgnored var presentActivity: ((ActivityTab?) -> Void)?
    @ObservationIgnored var previewLockScreen: (() -> Void)?
    /// Opens Settings at a pane (nil: the last one shown); set by the menu bar (`AppDelegate`).
    @ObservationIgnored var showSettings: ((SettingsPane?) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var tray: TrayStore?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var audioRouteQuietUntil: Date?
    @ObservationIgnored private var lastAudioOutput: AudioOutput?
    @ObservationIgnored private var lowBatteryNotified = false
    /// IOKit's power-source change source and the Low Power Mode observer: both read the battery the moment it changes.
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var lowPowerObserver: NSObjectProtocol?
    @ObservationIgnored private var calendarMilestones = CalendarMilestones()
    @ObservationIgnored private var hourlyAlerts = HourlyAlertGate()
    @ObservationIgnored private var powerAlerts = PowerAlertGate()
    @ObservationIgnored private var peripheralAlerts = PeripheralLowAlerts()
    @ObservationIgnored private var peripheralNoticeDeviceIDs: Set<String> = []
    @ObservationIgnored private let sessionMonitor = NoticeSessionMonitor()
    @ObservationIgnored var systemNotifier: (@MainActor (String, String) -> Void)?

    init(defaults: UserDefaults = .standard, trayFile: URL? = nil,
         systemNotifier: (@MainActor (String, String) -> Void)? = nil) {
        self.defaults = defaults
        self.calendar = CalendarProvider(defaults: defaults)
        self.connectivity = ConnectivityProvider(defaults: defaults)
        self.weather = WeatherProvider(defaults: defaults)
        self.capture = CaptureProvider(resume: defaults)
        self.systemNotifier = systemNotifier
        noticePreferences = NoticePreferences.decode(defaults.data(forKey: "notices.v1"))
        lockScreen = LockScreenPreferences.decode(defaults.data(forKey: "lockscreen.v1"))
        soundNoticesEnabled = defaults.object(forKey: "sound.notices.enabled") as? Bool ?? true
        calendarAlertsEnabled = defaults.bool(forKey: "calendar.alerts.enabled")
        brightnessNoticesEnabled = defaults.object(forKey: "brightness.notices.enabled") as? Bool ?? true
        if let data = defaults.data(forKey: "preferences.v1"), let value = try? JSONDecoder().decode(Preferences.self, from: data) {
            var validated = value
            if !DisplaySelection.isValid(value.displayMode) { validated.displayMode = "main" }
            preferences = validated
        } else { preferences = Preferences() }
        capture.watchesScreen = preferences.screenActivity
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CamNotch", isDirectory: true)
        do {
            let store = try TrayStore(file: trayFile ?? root.appendingPathComponent("tray.json"))
            tray = store
            trayItems = store.items
        } catch {
            trayAvailable = false
            self.error = trf("File Tray could not be restored: %@ The saved data was not changed.", tr(error.localizedDescription))
        }
        notices.configure(noticePreferences)
    }

    var onboardingDone: Bool { defaults.bool(forKey: "onboarding.v1.done") }

    func completeOnboarding() { defaults.set(true, forKey: "onboarding.v1.done") }

    func start() {
        guard task == nil else { return }
        sessionMonitor.changed = { [weak self] suspended in self?.setNoticesSuspended(suspended) }
        sessionMonitor.lockChanged = { [weak self] locked in self?.screenLockChanged(locked) }
        sessionMonitor.start()
        screenLocked = sessionMonitor.locked
        refreshBattery()
        watchPower()
        hardwareHUD.perform = { [weak self] action, step in self?.handleHardwareKey(action, step: step) ?? .passThrough }
        audio.changed = { [weak self] previous, current in
            self?.handleAudioChange(previous: previous, current: current, at: Date())
        }
        audio.start()
        connectivity.changed = { [weak self] events in
            self?.handleConnectivityChanges(events, at: Date())
        }
        connectivity.sampled = { [weak self] devices in self?.handlePeripheralSample(devices, at: Date()) }
        connectivity.restoreIfAuthorized()
        weather.restoreIfAuthorized()
        brightness.changed = { [weak self] previous, current in
            guard let self, self.brightnessNoticesEnabled, !self.hardwareHUD.enabled else { return }
            _ = self.notices.show(title: tr("Brightness"), message: "", now: Date(), duration: 1.5,
                                  level: NoticeLevel(kind: .brightness, value: current, previousValue: previous))
        }
        if brightnessNoticesEnabled { brightness.start() }
        media.changed = { [weak self] previous, current in
            guard let self, self.noticePreferences.mediaChanges,
                  !previous.title.isEmpty, !current.title.isEmpty,
                  previous.identity != current.identity, current.playing else { return }
            _ = self.notices.show(title: current.title, message: current.artist, now: Date(),
                                  duration: 3, kind: .media)
        }
        media.start()
        transfers.finished = { [weak self] transfer in
            guard let self, !self.noticesSuspended else { return }
            _ = self.notices.show(title: transfer.kind == .airDrop ? tr("AirDrop received") : tr("Download finished"),
                                  message: transfer.name, now: Date(), duration: 3, kind: .transfer, url: transfer.url)
        }
        if preferences.transferActivity { transfers.start() }
        calendar.refresh()
        task = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                self?.tick()
            }
        }
    }

    /// IOKit posts a change when the charger is plugged or unplugged, the level moves or the warning level changes; the
    /// minute's poll stays for the time remaining, which it does not post.
    private func watchPower() {
        guard powerSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            // Added to the main run loop below, so this runs on the main thread.
            MainActor.assumeIsolated { Unmanaged<AppModel>.fromOpaque(context).takeUnretainedValue().refreshBattery() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        lowPowerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBattery() }
        }
    }

    func screenLockChanged(_ locked: Bool) {
        screenLocked = locked
        if noticePreferences.lockSounds { NSSound(named: NSSound.Name("Tink"))?.play() }
    }

    func handleConnectivityChanges(_ events: [ConnectivityChange], at date: Date) {
        guard !events.isEmpty else { return }
        if events.count == 1, let event = events.first {
            _ = notices.show(title: event.connected ? tr("Bluetooth connected") : tr("Bluetooth disconnected"),
                             message: event.device.name, now: date, duration: 5, connection: event)
        } else {
            let connected = events.filter(\.connected).count
            _ = notices.show(title: tr("Bluetooth devices updated"),
                             message: trf("%lld connected · %lld disconnected", connected, events.count - connected),
                             now: date, duration: 5, kind: .connectivity)
        }
    }

    func handleAudioChange(previous: AudioState, current: AudioState, at date: Date) {
        let priorOutput = previous.output ?? lastAudioOutput
        defer { if let output = current.output { lastAudioOutput = output } }
        if previous.output?.uid != current.output?.uid {
            // Route initialization can report several levels; these are not volume gestures.
            audioRouteQuietUntil = date.addingTimeInterval(1)
            // AirPods connecting switch the output a moment before their connection is announced: that notice says both.
            if soundNoticesEnabled, !hardwareHUD.enabled, let priorOutput, let output = current.output,
               priorOutput.uid != output.uid, !(connectivity.noticesEnabled && connectivity.announcesSoon(output)) {
                _ = notices.show(title: tr("Audio output"), message: output.name, now: date, duration: 2,
                                 audioOutput: AudioOutputNotice(name: output.name, appearance: output.appearance,
                                                                iconURL: output.appearance == .mac ? nil : output.iconURL, uid: output.uid),
                                 percent: VolumeScalar.percentage(current.volume), active: current.muted)
            }
            return
        }
        guard soundNoticesEnabled, !hardwareHUD.enabled, current.output != nil,
              audioRouteQuietUntil.map({ date >= $0 }) ?? true,
              let previousVolume = previous.volume, let volume = current.volume,
              let muted = current.muted, let previouslyMuted = previous.muted,
              muted != previouslyMuted || volume != previousVolume,
              let level = NoticeLevel(kind: .volume, value: Double(volume), muted: muted,
                                      previousValue: previouslyMuted ? 0 : Double(previousVolume), decibels: current.decibels) else { return }
        _ = notices.show(title: muted ? tr("Muted") : tr("Volume"),
                         message: "", now: date, duration: 1.5, level: level)
    }

    private func tick() {
        now = Date()
        if Int(now.timeIntervalSince1970 / 60) != Int(minute.timeIntervalSince1970 / 60) { minute = now; capture.heartbeat(at: now) }
        ticks += 1
        if notices.expires(at: now) { notices.expire(at: now) }
        calendar.recheckAuthorization()
        if !noticesSuspended, calendar.authorized && !calendar.selectionInvalid {
            handleCalendarMilestones(calendar.milestoneInput.events, at: now)
        } else { calendarMilestones.reset() }
        if !noticesSuspended && noticePreferences.hourlyChime {
            if hourlyAlerts.observe(at: now, calendar: .current), notices.canPresent(.hourly) {
                _ = notices.show(title: tr("On the hour"), message: now.formatted(date: .omitted, time: .shortened), now: now, duration: 3, kind: .hourly)
                NSSound(named: NSSound.Name("Tink"))?.play()
            }
        } else { hourlyAlerts.reset() }
        if !noticesSuspended && watchesCapture {
            capture.listen()
            if ticks.isMultiple(of: 2) { capture.refreshScreen() }
            // shortcut: an app already listed that starts input on an already-running mic fires nothing; re-read while capturing.
            if ticks.isMultiple(of: 15), !capture.state.microphone.isEmpty || capture.state.camera { capture.refresh() }
            // Every second while ringing, so the time starts when the call is answered.
            if preferences.callActivity, ticks.isMultiple(of: 3) || capture.callRinging { capture.readCallClock() }
        }
        if !transfers.transfers.isEmpty { transfers.refresh() }
        if ticks.isMultiple(of: 30) { refreshBattery(); audio.refresh() }
        if ticks.isMultiple(of: 60) { calendar.refresh() }
    }

    func refreshBattery() {
        var value = BatterySnapshot()
        value.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        value.warning = IOPSGetBatteryWarningLevel() != kIOPSLowBatteryWarningNone
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = desc[kIOPSCurrentCapacityKey] as? Int,
                      let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
                value.percentage = min(100, Swift.max(0, Int((Double(current) / Double(max) * 100).rounded())))
                value.charging = desc[kIOPSIsChargingKey] as? Bool ?? false
                value.onAC = desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                break
            }
        }
        if value.percentage != nil {
            value.remainingSeconds = BatterySnapshot.validatedRemaining(IOPSGetTimeRemainingEstimate(), onAC: value.onAC)
        }
        applyBatterySnapshot(value, at: Date())
    }

    func applyBatterySnapshot(_ value: BatterySnapshot, at date: Date) {
        let transitions = powerAlerts.observe(onAC: value.onAC, lowPower: value.lowPower, percentage: value.percentage)
        if !noticesSuspended && noticePreferences.powerNotices {
            var updates: [(title: String, kind: NoticeKind)] = []
            for transition in transitions {
                let title: String
                let kind: NoticeKind
                switch transition {
                case .connected: title = tr("Power connected"); kind = .power
                case .disconnected: title = tr("On battery power"); kind = .power
                case .lowPowerOn: title = tr("Low Power Mode on"); kind = .lowPower
                case .lowPowerOff: title = tr("Low Power Mode off"); kind = .lowPower
                case .fullyCharged: title = tr("Battery fully charged"); kind = .power
                }
                updates.append((title, kind))
            }
            if let first = updates.first {
                let details = ([value.percentage.map { "\($0)%" }].compactMap { $0 } + updates.dropFirst().map(\.title)).joined(separator: " · ")
                _ = notices.show(title: first.title, message: details, now: date, duration: 5, kind: first.kind,
                                 percent: value.percentage, active: first.kind == .lowPower ? value.lowPower : value.onAC)
            }
        }
        // When macOS itself warns, so the notch agrees with the system (its level has its own hysteresis).
        if !preferences.batteryAlerts || value.onAC || value.charging || !value.warning {
            lowBatteryNotified = false
        }
        if let percent = value.percentage, (0...100).contains(percent),
           !noticesSuspended, preferences.batteryAlerts, !value.onAC, !value.charging,
           value.warning, !lowBatteryNotified {
            _ = notices.show(title: tr("Low battery"), message: trf("%lld%% remaining", percent), now: date, duration: 8,
                             level: NoticeLevel(kind: .battery, value: Double(percent) / 100,
                                                previousValue: battery.percentage.map { Double($0) / 100 }))
            systemNotifier?("Low battery", trf("%lld%% remaining", percent))
            lowBatteryNotified = true
        }
        battery = value
    }

    func startFocusObservation() {
        notices.setFocusRestricted(true) // Unknown stays conservative until a supported snapshot exists.
        focus.changed = { [weak self] previous, current in
            guard let self else { return }
            self.notices.setFocusRestricted(current?.active ?? true)
            guard let previous, let current, previous != current else { return }
            _ = self.notices.show(title: current.active ? tr("Focus on") : tr("Focus off"),
                                  message: current.active ? (current.name ?? tr("Focus")) : "", now: Date(), duration: 5, kind: .focus,
                                  active: current.active)
        }
        focus.start()
        notices.setFocusRestricted(focus.snapshot?.active ?? true)
    }

    func stopFocusObservation() {
        focus.stop(); focus.changed = nil
        notices.setFocusRestricted(false)
        notices.dismiss(kind: .focus)
    }

    func setNoticesSuspended(_ suspended: Bool) {
        guard noticesSuspended != suspended else { return }
        noticesSuspended = suspended
        notices.setSuppressed(suspended)
        if suspended { peripheralNoticeDeviceIDs.removeAll() }
        calendarMilestones.reset(); hourlyAlerts.reset(); powerAlerts.reset()
    }

    func handlePeripheralSample(_ devices: [ConnectedPeripheral], at date: Date) {
        let connectedIDs = Set(devices.map(\.id))
        if devices.isEmpty || !peripheralNoticeDeviceIDs.isSubset(of: connectedIDs) {
            notices.dismiss(kind: .peripheralBattery)
            peripheralNoticeDeviceIDs.removeAll()
        }
        guard noticePreferences.powerNotices, !noticesSuspended else { return }
        let warnings = peripheralAlerts.observe(devices, threshold: NoticePreferences.peripheralThreshold)
        guard !warnings.isEmpty else { return }
        let details = warnings.prefix(3).map { warning -> String in
            let channel: String
            switch warning.channel { case .device: channel = tr("Device"); case .left: channel = tr("Left"); case .right: channel = tr("Right"); case .caseBattery: channel = tr("Case") }
            return "\(warning.device.name) · \(channel) \(warning.percentage)%"
        }.joined(separator: "; ")
        let lowest = warnings.min { $0.percentage < $1.percentage }
        let admitted = notices.show(title: tr("Low peripheral battery"), message: details, now: date, duration: 8, kind: .peripheralBattery,
                                    percent: lowest?.percentage, device: lowest?.device)
        peripheralNoticeDeviceIDs = admitted == nil ? [] : Set(warnings.prefix(3).map { $0.device.id })
        systemNotifier?("Low peripheral battery", trf("Battery levels below %lld%%: %lld. Values may be cached.", NoticePreferences.peripheralThreshold, warnings.count))
    }

    func handleCalendarMilestones(_ events: [CalendarMilestones.Event], at date: Date) {
        guard !noticesSuspended else { calendarMilestones.reset(); return }
        let alerts = calendarMilestones.observe(events, at: date, leadMinutes: noticePreferences.calendarLeadMinutes)
        for alert in alerts {
            let title: String
            switch alert.stage {
            case .upcoming: guard noticePreferences.calendarUpcoming else { continue }; title = tr("Calendar event soon")
            case .starting: guard calendarAlertsEnabled else { continue }; title = tr("Calendar event starting")
            case .ended: continue // the event's page already says it is over
            }
            let message = trf("Selected calendar events: %lld.", alert.count)
            _ = notices.show(title: title, message: message, now: date, duration: 4, kind: .calendar)
            systemNotifier?(title, message)
        }
    }

    func addFiles(_ urls: [URL]) {
        guard trayAvailable, var store = tray else { return }
        do { try store.add(urls); tray = store; trayItems = store.items }
        catch { self.error = tr(error.localizedDescription) }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Add References")
        panel.begin { [weak self] result in
            guard result == .OK else { return }
            Task { @MainActor [weak self] in self?.addFiles(panel.urls) }
        }
    }
    func removeFile(_ item: TrayItem) {
        guard var store = tray else { return }
        do { try store.remove(id: item.id); tray = store; trayItems = store.items }
        catch { self.error = tr(error.localizedDescription) }
    }
    func resolveFile(_ item: TrayItem) -> URL? {
        guard var store = tray else { return nil }
        do {
            let url = try store.refresh(id: item.id)
            tray = store
            trayItems = store.items
            return url
        } catch {
            self.error = trf("This file reference could not be refreshed. %@ The original file was not changed.", tr(error.localizedDescription))
            return nil
        }
    }
    /// Drops the references whose file left the place it was dragged from.
    func forgetMoved(_ held: [(item: TrayItem, url: URL)]) {
        for entry in held where trayItems.contains(where: { $0.id == entry.item.id }) && !FileManager.default.fileExists(atPath: entry.url.path) {
            removeFile(entry.item)
        }
    }
    func chooseMoveDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = tr("Move Here")
        panel.begin { [weak self] result in
            guard result == .OK, let folder = panel.url else { return }
            Task { @MainActor [weak self] in self?.moveTray(to: folder) }
        }
    }
    /// Moves every held file into `folder` and empties the tray. A file whose name is taken there is never overwritten:
    /// it stays where it was and in the tray.
    func moveTray(to folder: URL) {
        var failed: [String] = []
        for item in trayItems {
            guard let source = resolveFile(item) else { failed.append(item.name); continue }
            let target = folder.appendingPathComponent(source.lastPathComponent)
            do {
                if source.standardizedFileURL != target.standardizedFileURL { try FileManager.default.moveItem(at: source, to: target) }
                removeFile(item)
            } catch { failed.append(item.name) }
        }
        if !failed.isEmpty { error = trf("Could not move %@. They stay in the tray.", failed.formatted(.list(type: .and))) }
    }
    func reveal(_ item: TrayItem) {
        guard let url = resolveFile(item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    private func handleHardwareKey(_ action: HardwareKey.Action, step: Double) -> HardwareKeySession.Outcome {
        switch action {
        case .brightnessUp, .brightnessDown:
            brightness.refresh()
            guard let initial = brightness.value, brightness.writable else { return .passThrough }
            let target = min(1, max(0, initial + (action == .brightnessUp ? step : -step)))
            brightness.setValue(target)
            guard brightness.error == nil, let actual = brightness.value, abs(actual - target) <= 0.02 else { return .uncertain }
            _ = notices.show(title: tr("Brightness"), message: "", now: Date(), duration: 1.5,
                             level: NoticeLevel(kind: .brightness, value: actual, previousValue: initial))
            return .handled
        case .volumeUp, .volumeDown, .mute:
            audio.refresh()
            guard let output = audio.state.output else { return .passThrough }
            if action == .mute {
                guard audio.state.canSetMute, let muted = audio.state.muted else { return .passThrough }
                audio.setMuted(!muted)
                guard audio.error == nil, audio.state.output == output, audio.state.muted == !muted else { return .uncertain }
                _ = notices.show(title: !muted ? tr("Muted") : tr("Unmuted"), message: output.name, now: Date(), duration: 1.5,
                                 level: audio.state.volume.flatMap { NoticeLevel(kind: .volume, value: Double($0), muted: !muted,
                                                                               previousValue: muted ? 0 : Double($0), decibels: audio.state.decibels) },
                                 kind: .volume, active: !muted)
            } else {
                guard audio.state.canSetVolume, audio.state.muted == false, let initial = audio.state.volume else { return .passThrough }
                let target = min(1, max(0, Double(initial) + (action == .volumeUp ? step : -step)))
                audio.setVolume(target)
                guard audio.error == nil, audio.state.output == output,
                      let actual = audio.state.volume, abs(Double(actual) - target) <= 0.02 else { return .uncertain }
                _ = notices.show(title: tr("Volume"), message: "", now: Date(), duration: 1.5,
                                 level: NoticeLevel(kind: .volume, value: Double(actual), previousValue: Double(initial), decibels: audio.state.decibels))
            }
            return .handled
        }
    }

    func stop() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        lowPowerObserver = nil
        sessionMonitor.stop()
        screenLocked = false
        stopFocusObservation()
        notices.clear()
        powerAlerts.reset(); peripheralAlerts.reset(); peripheralNoticeDeviceIDs.removeAll()
        calendarMilestones.reset(); hourlyAlerts.reset()
        hardwareHUD.stop()
        hardwareHUD.perform = nil
        connectivity.stop()
        connectivity.changed = nil
        connectivity.sampled = nil
        media.changed = nil
        transfers.stop(); transfers.finished = nil
        capture.heartbeat(); capture.reset()
        audioRouteQuietUntil = nil
        lastAudioOutput = nil
        task?.cancel(); task = nil
        media.stop(); audio.stop(); audio.changed = nil; calendar.stop(); weather.stop(); brightness.stop(); brightness.changed = nil
    }
}

#if CAMNOTCH_QA
extension AppModel {
    /// QA builds only: `count` placeholder files in the tray, in memory (the saved tray is not touched).
    func qaHold(_ count: Int) {
        trayItems = (0..<count).compactMap { index in
            let json = #"{"id":"\#(UUID().uuidString)","name":"QA \#(index + 1).txt","bookmark":""}"#
            return try? JSONDecoder().decode(TrayItem.self, from: Data(json.utf8))
        }
    }
}
#endif
