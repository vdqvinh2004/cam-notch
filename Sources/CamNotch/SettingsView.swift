import AppKit
import CamKit
import ServiceManagement
import SwiftUI
import CamNotchCore
import UserNotifications

/// Settings panes, in toolbar order: General first and Updates last (Cam Design System), folded to fit a preference
/// toolbar: Notices holds battery and Focus, HUD holds sound and display, Calendar holds weather.
enum SettingsPane: String, CaseIterable {
    case general, notices, media, hud, devices, calendar, tools, lockScreen, updates
    var title: String {
        switch self {
        case .general: tr("General")
        case .notices: tr("Notices")
        case .media: tr("Media")
        case .hud: tr("HUD")
        case .devices: tr("Devices")
        case .calendar: tr("Calendar")
        case .tools: tr("Tools")
        case .lockScreen: tr("Lock Screen")
        case .updates: tr("Updates")
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .notices: "bell.badge"
        case .media: "music.note"
        case .hud: "speaker.wave.2"
        case .devices: "headphones"
        case .calendar: "calendar"
        case .tools: "tray"
        case .lockScreen: "lock.display"
        case .updates: "arrow.down.circle"
        }
    }
}

/// One Settings pane, rebuilt when the language changes so every string follows it.
struct SettingsPaneView: View {
    @Bindable var model: AppModel
    let shell: ShellState
    let pane: SettingsPane

    var body: some View {
        Group {
            switch pane {
            case .general: GeneralSettings(model: model, shell: shell)
            case .notices: NoticesSettings(model: model)
            case .media: MediaSettings(model: model)
            case .hud: HUDSettings(model: model)
            case .devices: CamSettingsPane { ConnectivitySettingsControls(provider: model.connectivity) }
            case .calendar: CalendarSettings(model: model)
            case .tools: ToolsSettings(model: model)
            case .lockScreen: LockScreenSettings(model: model)
            case .updates: UpdateSettings(shell: shell, updates: shell.updates)
            }
        }
        .id(shell.language)
        .frame(minWidth: CamSettings.minimumSize.width, maxWidth: .infinity, minHeight: CamSettings.minimumSize.height, maxHeight: .infinity)
    }
}

/// A problem that needs the person, shown first in every pane so it is never scrolled away.
private struct AttentionSection: View {
    @Bindable var model: AppModel
    var body: some View {
        if let error = model.error {
            Section {
                CamNoticeCard(tone: .warning, systemImage: "exclamationmark.triangle", title: tr("Needs attention"), message: error,
                              actionTitle: tr("Dismiss")) { model.error = nil }
            }
        }
    }
}

struct GeneralSettings: View {
    @Bindable var model: AppModel
    @Bindable var shell: ShellState
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var displays = DisplayChoice.current()

    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section(tr("Notch")) {
                Toggle(tr("Expand live activities on hover"), isOn: $model.preferences.expandOnHover)
                Toggle(tr("Hide in full-screen apps"), isOn: $model.preferences.hideInFullScreen)
                Toggle(tr("Translucent surface"), isOn: $model.preferences.translucent)
                Picker(tr("Display"), selection: $model.preferences.displayMode) {
                    Text(tr("Main display")).tag("main")
                    Text(tr("All displays")).tag("all")
                    Text(tr("Built-in display")).tag("built-in")
                    ForEach(displays) { display in Text(display.name).tag(display.id) }
                    if model.preferences.displayMode.hasPrefix("display:"), !displays.contains(where: { $0.id == model.preferences.displayMode }) {
                        Text(tr("Disconnected display (main display for now)")).tag(model.preferences.displayMode)
                    }
                }
            }
            Section {
                Toggle(tr("Show two activities at once"), isOn: $model.preferences.dualActivities)
                Toggle(isOn: $model.preferences.compactIsland) {
                    Text(tr("Compact island"))
                    Text(tr("Only the icon beside the camera; the time, count or progress stays on the right."))
                }
                Toggle(tr("Now Playing"), isOn: $model.preferences.mediaActivity)
                Toggle(tr("Upcoming events"), isOn: $model.preferences.eventActivity)
                Toggle(tr("Calls"), isOn: $model.preferences.callActivity)
                Toggle(tr("Microphone and camera in use"), isOn: $model.preferences.captureActivity)
                Toggle(tr("Screen recording"), isOn: $model.preferences.screenActivity)
                Toggle(tr("Downloads and AirDrop"), isOn: $model.preferences.transferActivity)
            } header: {
                Text(tr("Live activities"))
            } footer: {
                Text(tr("The most important activity shows in the closed notch; open it to see the others and the weather. An event shows from its lead time (Notices) until it ends. A call is a calling app such as FaceTime or Zoom using the microphone; macOS does not tell apps about incoming calls. Nothing is recorded or sent anywhere."))
            }
            Section {
                Toggle(tr("Swipe gestures"), isOn: $model.preferences.swipeGestures)
                Toggle(tr("Haptic feedback"), isOn: $model.preferences.haptics)
            } header: {
                Text(tr("Trackpad"))
            } footer: {
                Text(tr("Swipe down on the notch to open it and up to hide it. Swipe sideways to change tracks, or activities while it is open. Every gesture has a click, menu or keyboard alternative. Haptics need a Force Touch trackpad."))
            }
            CamAppSection(language: $shell.language,
                          launchAtLogin: Binding(get: { loginStatus == .enabled }, set: setLogin),
                          launchHelp: tr("Open CamNotch at login so the notch is ready after a restart")) {
                if loginStatus == .requiresApproval {
                    Text(tr("Allow CamNotch in System Settings › General › Login Items.")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = DisplayChoice.current()
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { model.error = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }
}

struct NoticesSettings: View {
    @Bindable var model: AppModel
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            NoticeSettingsControls(model: model)
            FocusSettingsControls(model: model)
            Section {
                LabeledContent(tr("System notifications"), value: NotificationManager.label(for: status))
                Button(status == .notDetermined ? tr("Enable Notifications…") : tr("Refresh Status")) {
                    Task {
                        if status == .notDetermined { _ = await NotificationManager.shared.requestAuthorization() }
                        status = await NotificationManager.shared.authorizationStatus()
                    }
                }
            } header: {
                Text(tr("System notifications"))
            } footer: {
                Text(tr("Low-battery warnings and, when on, event-start notices. Event notices never contain titles or calendar names."))
            }
        }
        .task { status = await NotificationManager.shared.authorizationStatus() }
    }
}

struct MediaSettings: View {
    @Bindable var model: AppModel
    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                LabeledContent(tr("Status")) { MediaStatusLabel(media: model.media) }
                if let error = model.media.error { CamStatusLabel(error, systemImage: "exclamationmark.triangle", tone: .warning) }
                Button(tr("Refresh Media")) { model.media.refresh() }
            } header: {
                Text(tr("Now Playing"))
            } footer: {
                Text(tr("Reads the system's Now Playing information. No microphone or system-audio capture is started. Playback controls and seeking appear only when the current player supports them."))
            }
        }
    }
}

private struct WeatherStatusLabel: View {
    let weather: WeatherProvider
    var body: some View {
        switch weather.status {
        case .disconnected: CamStatusLabel(weather.enabled ? tr("Waiting") : tr("Off"), systemImage: "cloud")
        case .locating, .loading: CamStatusLabel(tr("Connecting…"), systemImage: "hourglass")
        case .ready: CamStatusLabel(weather.error == nil ? tr("Up to date") : tr("Showing the last forecast"),
                                    systemImage: weather.error == nil ? "checkmark.circle.fill" : "clock.badge.exclamationmark",
                                    tone: weather.error == nil ? .success : .warning)
        case .unavailable: CamStatusLabel(tr("Unavailable"), systemImage: "exclamationmark.triangle", tone: .warning)
        }
    }
}

private struct MediaStatusLabel: View {
    let media: MediaProvider
    var body: some View {
        switch media.status {
        case .loading: CamStatusLabel(tr("Connecting…"), systemImage: "hourglass")
        case .ready: CamStatusLabel(media.snapshot.playing ? tr("Playing") : tr("Paused"), systemImage: media.snapshot.playing ? "play.fill" : "pause.fill", tone: .success)
        case .empty: CamStatusLabel(tr("Nothing playing"), systemImage: "music.note")
        case .unavailable: CamStatusLabel(tr("Unavailable"), systemImage: "exclamationmark.triangle", tone: .warning)
        }
    }
}

struct HUDSettings: View {
    @Bindable var model: AppModel
    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                Toggle(tr("Volume and output notices"), isOn: $model.soundNoticesEnabled)
                Toggle(tr("Brightness notices"), isOn: $model.brightnessNoticesEnabled)
            } header: {
                Text(tr("Notices"))
            } footer: {
                Text(tr("CamNotch observes changes without intercepting keys. The macOS HUD keeps working alongside it."))
            }
            Section {
                Text(model.hardwareHUD.status)
                if model.hardwareHUD.enabled {
                    Button(tr("Turn Off Key Replacement")) { model.hardwareHUD.stop() }
                } else {
                    Button(tr("Replace Volume and Brightness Keys for This Session")) { model.hardwareHUD.enable() }
                }
                Button(tr("Open Accessibility Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                }
            } header: {
                Text(tr("Key replacement — optional"))
            } footer: {
                Text(tr("Needs Accessibility access. Off at every launch, and stops on lock, sleep or any failure. Shift-Option gives fine steps. A write with an uncertain result is never repeated: replacement stops instead."))
            }
        }
    }
}

struct CalendarSettings: View {
    @Bindable var model: AppModel
    @State private var choosing = false

    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                LabeledContent(tr("Status"), value: model.calendar.authorized ? tr("Connected") : tr("Not connected"))
                Button(tr("Connect Calendar…")) { Task { await model.calendar.requestAccess() } }
                    .disabled(model.calendar.requesting || model.calendar.authorized)
                Button(tr("Choose Calendars…")) { choosing = true }.disabled(!model.calendar.authorized)
                Button(tr("Open Calendar Privacy Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
                }
                if let error = model.calendar.error { CamStatusLabel(error, systemImage: "exclamationmark.triangle", tone: .warning) }
            } header: {
                Text(tr("Calendar"))
            } footer: {
                Text(tr("Upcoming events are kept in memory only."))
            }
            Section {
                Toggle(tr("Local weather"), isOn: Binding(get: { model.weather.enabled },
                                                          set: { $0 ? model.weather.connect() : model.weather.disconnect() }))
                LabeledContent(tr("Status")) { WeatherStatusLabel(weather: model.weather) }
                if let error = model.weather.error { CamStatusLabel(error, systemImage: "exclamationmark.triangle", tone: .warning) }
            } header: {
                Text(tr("Weather"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Each refresh, about every 30 minutes while on, sends your location rounded to about 1 km to Open-Meteo. Neither the location nor the forecast is saved. Temperatures follow the unit in Language & Region settings."))
                    Link(tr("Weather data by Open-Meteo (CC BY 4.0)"), destination: WeatherProvider.attributionURL)
                }
            }
        }
        .sheet(isPresented: $choosing) { CalendarSelectionSheet(provider: model.calendar) }
    }
}

struct ToolsSettings: View {
    @Bindable var model: AppModel
    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                LabeledContent(tr("Saved references"), value: "\(model.trayItems.count)")
                Button(tr("Add Files…")) { model.chooseFiles() }.disabled(!model.trayAvailable)
            } header: {
                Text(tr("File Tray"))
            } footer: {
                Text(tr("Drop files or folders onto the notch to hold them. Drag the stack into a folder to move them all there. Removing one from the tray never moves or deletes the file."))
            }
        }
    }
}

struct LockScreenSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        let widgets = model.lockScreen.widgets
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                Toggle(tr("Show widgets on the lock screen"), isOn: $model.lockScreen.widgets)
                    .disabled(!LockScreenController.available)
                Toggle(tr("Now Playing"), isOn: $model.lockScreen.nowPlaying).disabled(!widgets)
                Toggle(tr("Battery"), isOn: $model.lockScreen.battery).disabled(!widgets)
                Toggle(tr("Bluetooth device batteries"), isOn: $model.lockScreen.connectivity).disabled(!widgets)
                Toggle(tr("Focus"), isOn: $model.lockScreen.focus).disabled(!widgets)
                Toggle(tr("Weather"), isOn: $model.lockScreen.weather).disabled(!widgets)
                Toggle(tr("Next event"), isOn: $model.lockScreen.calendar).disabled(!widgets)
                if LockScreenController.available {
                    Button(tr("Preview for 8 Seconds")) { model.previewLockScreen?() }.disabled(!widgets)
                } else {
                    CamStatusLabel(tr("Unavailable on this version of macOS"), systemImage: "exclamationmark.triangle", tone: .warning)
                }
            } header: {
                Text(tr("Widgets"))
            } footer: {
                Text(tr("Anyone at your Mac can read the lock screen: turn on only what you are happy to show. Each widget appears only when its source is on in Settings. Widgets sit below the clock, never over the login controls."))
            }
            Section(tr("Now Playing")) {
                Picker(tr("Style"), selection: $model.lockScreen.mediaStyle) {
                    Text(tr("Glass")).tag(LockScreenPreferences.MediaStyle.glass)
                    Text(tr("See-through")).tag(LockScreenPreferences.MediaStyle.clear)
                }
                .pickerStyle(.segmented)
                Stepper(trf("Hide after pausing for %lld min", model.lockScreen.idleMinutes), value: $model.lockScreen.idleMinutes,
                        in: LockScreenPreferences.idleRange)
                Toggle(tr("Show volume control"), isOn: $model.lockScreen.volumeControl)
                LabeledContent(tr("Position")) {
                    HStack {
                        Slider(value: Binding(get: { Double(model.lockScreen.offset) }, set: { model.lockScreen.offset = Int($0.rounded()) }),
                               in: Double(LockScreenPreferences.offsetRange.lowerBound)...Double(LockScreenPreferences.offsetRange.upperBound),
                               step: 10) { Text(tr("Position")) }
                            .labelsHidden()
                            .accessibilityValue(trf("%lld points", model.lockScreen.offset))
                        Text(trf("%lld pt", model.lockScreen.offset)).monospacedDigit().frame(minWidth: 52, alignment: .trailing)
                    }
                }
            }
            .disabled(!widgets || !model.lockScreen.nowPlaying)
            Section {
                Toggle(tr("Play a sound on lock and unlock"), isOn: $model.noticePreferences.lockSounds)
                Toggle(tr("Keep the display on after locking"), isOn: $model.lockScreen.keepAwake)
                Stepper(model.lockScreen.keepAwakeMinutes == 1 ? tr("For 1 minute") : trf("For %lld minutes", model.lockScreen.keepAwakeMinutes),
                        value: $model.lockScreen.keepAwakeMinutes, in: LockScreenPreferences.keepAwakeRange)
                    .disabled(!model.lockScreen.keepAwake)
            } header: {
                Text(tr("Lock and unlock"))
            } footer: {
                Text(tr("CamNotch never locks or unlocks your Mac. Keeping the display on uses more battery; it ends when you unlock or after the time you set."))
            }
        }
    }
}

struct UpdateSettings: View {
    let shell: ShellState
    @ObservedObject var updates: UpdateController

    var body: some View {
        CamSettingsPane {
            CamUpdatesSettings(automaticChecks: Binding(get: { updates.automaticChecks }, set: { updates.setAutomaticChecks($0) })) {
                CamUpdatesView(identity: .camNotch, snapshot: shell.updateSnapshot ?? updates.snapshot, canCheck: updates.canCheck,
                               canInstall: updates.canInstall, onCheck: updates.check, onInstall: { updates.installAvailable(consented: $0) })
            }
        }
    }
}
