import AppKit
import CamKit
import SwiftUI
import CamNotchCore
import UserNotifications

/// Settings panes, in toolbar order: General first and Updates last (Cam Design System), folded to fit a preference
/// toolbar: Notices holds battery and Focus, HUD holds sound and display, Calendar holds weather. Now Playing has no pane:
/// its switch is in General, and its status and Refresh are on the island's own player page. The File Tray has no pane:
/// files are dropped on the notch, or added with Add Files… in the menu bar menu or on the tray's page.
enum SettingsPane: String, CaseIterable {
    case general, notices, devices, calendar, lockScreen, updates
    var title: String {
        switch self {
        case .general: tr("General")
        case .notices: tr("Notices")
        case .devices: tr("Devices")
        case .calendar: tr("Calendar")
        case .lockScreen: tr("Lock Screen")
        case .updates: tr("Updates")
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .notices: "bell.badge"
        case .devices: "headphones"
        case .calendar: "calendar"
        case .lockScreen: "lock.display"
        case .updates: "arrow.down.circle"
        }
    }
}

extension View {
    /// A setting that applies only while another is on: disabled, and drawn so, label and control alike. In a grouped
    /// Form a disabled switch keeps its full colour (blue when on) and its label full strength (seen on macOS 27), so the
    /// row still looks usable; the whole row is faded instead, as System Settings draws one. Half strength: at 0.4 an
    /// off switch all but vanished on the light grouped background.
    func enabled(_ on: Bool) -> some View {
        disabled(!on).opacity(on ? 1 : 0.5)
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
            case .devices: CamSettingsPane { ConnectivitySettingsControls(provider: model.connectivity) }
            case .calendar: CalendarSettings(model: model)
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
    @State private var displays = DisplayChoice.current()

    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            Section(tr("Notch")) {
                Toggle(tr("Expand live activities on hover"), isOn: $model.preferences.expandOnHover)
                Toggle(tr("Hide in full-screen apps"), isOn: $model.preferences.hideInFullScreen)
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
                AccessibilityAccessRow()
            } header: {
                Text(tr("Live activities"))
            } footer: {
                Text(tr("The closed notch shows the most important activity; open it for the others and the weather. Events appear from their lead time, set in Notices. A call is an app such as FaceTime or Zoom using the microphone; nothing is recorded or sent."))
            }
            Section {
                Toggle(tr("Swipe gestures"), isOn: $model.preferences.swipeGestures)
            } header: {
                Text(tr("Trackpad"))
            } footer: {
                Text(tr("Swipe down on the notch to open it, up to hide it, sideways to change tracks or activities. Haptics need a Force Touch trackpad."))
            }
            CamAppSection(language: $shell.language, loginItem: shell.loginItem,
                          launchHelp: tr("Open CamNotch at login so the notch is ready after a restart"))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = DisplayChoice.current()
        }
    }
}

struct NoticesSettings: View {
    @Bindable var model: AppModel
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        CamSettingsPane {
            AttentionSection(model: model)
            NoticeSettingsControls(model: model)
            HUDSettingsControls(model: model)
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

/// The one Accessibility grant, which macOS does not report changing: checked every 2 seconds.
struct AccessibilityAccessRow: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            LabeledContent {
                if AccessibilityAccess.granted {
                    CamStatusLabel(tr("Allowed"), systemImage: "checkmark.circle.fill", tone: .success)
                } else {
                    Button(tr("Allow Accessibility…")) { AccessibilityAccess.request() }
                }
            } label: {
                Text(tr("Accessibility"))
                Text(tr("FaceTime's own call time, and full screen told exactly. Also needed for key replacement."))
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

/// Volume and brightness notices, in the Notices pane.
struct HUDSettingsControls: View {
    @Bindable var model: AppModel
    var body: some View {
            Section {
                Toggle(tr("Volume and output notices"), isOn: $model.soundNoticesEnabled)
                Toggle(tr("Brightness notices"), isOn: $model.brightnessNoticesEnabled)
            } header: {
                Text(tr("Volume and brightness"))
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
                AccessibilityAccessRow()
            } header: {
                Text(tr("Key replacement — optional"))
            } footer: {
                Text(tr("Needs Accessibility access. Turns off at every launch and on lock, sleep or any error. Hold Shift-Option for finer steps."))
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
                    Text(tr("While on, your location, rounded to about 1 km, goes to Open-Meteo about every 30 minutes. Nothing is saved. Units follow Language & Region."))
                    Link(tr("Weather data by Open-Meteo (CC BY 4.0)"), destination: WeatherProvider.attributionURL)
                }
            }
        }
        .sheet(isPresented: $choosing) { CalendarSelectionSheet(provider: model.calendar) }
    }
}

struct LockScreenSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        let widgets = model.lockScreen.widgets && LockScreenController.available
        CamSettingsPane {
            AttentionSection(model: model)
            Section {
                Toggle(tr("Show widgets on the lock screen"), isOn: $model.lockScreen.widgets)
                    .disabled(!LockScreenController.available)
                Toggle(tr("Now Playing"), isOn: $model.lockScreen.nowPlaying).enabled(widgets)
                Toggle(tr("Battery"), isOn: $model.lockScreen.battery).enabled(widgets)
                Toggle(tr("Bluetooth device batteries"), isOn: $model.lockScreen.connectivity).enabled(widgets)
                Toggle(tr("Focus"), isOn: $model.lockScreen.focus).enabled(widgets)
                Toggle(tr("Weather"), isOn: $model.lockScreen.weather).enabled(widgets)
                Toggle(tr("Next event"), isOn: $model.lockScreen.calendar).enabled(widgets)
                if LockScreenController.available {
                    Button(tr("Preview for 8 Seconds")) { model.previewLockScreen?() }.disabled(!widgets)
                } else {
                    CamStatusLabel(tr("Unavailable on this version of macOS"), systemImage: "exclamationmark.triangle", tone: .warning)
                }
            } header: {
                Text(tr("Widgets"))
            } footer: {
                Text(tr("Anyone at your Mac can see the lock screen, so turn on only what you are happy to show. A widget appears only while its source is on."))
            }
            Section {
                Toggle(tr("Play a sound on lock and unlock"), isOn: $model.noticePreferences.lockSounds)
                Toggle(tr("Keep the display on after locking"), isOn: $model.lockScreen.keepAwake)
            } header: {
                Text(tr("Lock and unlock"))
            } footer: {
                Text(tr("CamNotch never locks or unlocks your Mac. Keeping the display on uses more battery; it ends when you unlock or after 10 minutes."))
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
