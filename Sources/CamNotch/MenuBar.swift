import AppKit
import CamKit
import Combine
import SwiftUI

// CamNotch lives in the menu bar (Cam Design System): no Dock icon. Any click on its icon opens one short menu with the
// notch actions, then Settings…, Check for Updates…, About and Quit. Settings is CamKit's preference window.

/// What the app shell shows besides the notch: the language and the update state.
@MainActor @Observable final class ShellState {
    var language: CamLanguageChoice {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: "language")
            CamLanguage.isVietnamese = CamLanguage.resolve(language)
        }
    }
    /// Launch at login as macOS reports it (Settings › General › App).
    let loginItem = CamLoginItem()
    /// Copied from `updates` by the menu bar's subscription, so the Updates pane redraws (as in cam-face).
    var updateSnapshot: UpdateSnapshot?
    @ObservationIgnored private(set) lazy var updates: UpdateController = {
        let updates = UpdateController(identity: .camNotch)
        updates.onInstallLaunched = { NSApp.terminate(nil) }
        return updates
    }()

    init() {
        language = CamLanguageChoice(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
        CamLanguage.isVietnamese = CamLanguage.resolve(language)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(systemNotifier: { title, body in NotificationManager.shared.post(title: title, body: body) })
    let shell = ShellState()
    var coordinator: NotchCoordinator?
    var lockScreen: LockScreenController?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var settings: CamSettingsWindow?
    private var onboardingWindow: NSWindow?
    private var updateWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let coordinator = NotchCoordinator(model: model)
        self.coordinator = coordinator
        let lockScreen = LockScreenController(model: model)
        self.lockScreen = lockScreen
        model.previewLockScreen = { [weak lockScreen] in lockScreen?.preview() }
        model.configurationChanged = { [weak coordinator] in coordinator?.rebuild() }
        model.presentActivity = { [weak coordinator] tab in coordinator?.show(tab) }
        model.showSettings = { [weak self] pane in self?.showSettings(pane) }
        model.start()
        #if CAMNOTCH_QA
        model.stageQAScene()
        if ProcessInfo.processInfo.environment["CAMNOTCH_QA"]?.contains("menu") == true {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.statusItem.button?.performClick(nil) }
        }
        #endif
        observe()
        // @Published sends before the value is set, so the render runs on the next turn.
        updateWatch = shell.updates.$snapshot.removeDuplicates().sink { [weak self] snapshot in
            Task { @MainActor in
                self?.shell.updateSnapshot = snapshot
                self?.renderStatusItem()
            }
        }
        if !model.onboardingDone { showOnboarding() }
        // QA: `--settings <pane>` opens Settings at a pane, since a background launch cannot reach the menu bar icon.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--settings") {
            showSettings(arguments.dropFirst(index + 1).first.flatMap(SettingsPane.init(rawValue:)))
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        model.addFiles(urls)
        coordinator?.show(.files)
    }

    /// Opening CamNotch again (Finder, Spotlight) while it runs shows Settings, at Updates while an update waits.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(availableUpdate != nil ? .updates : nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockScreen?.stop()
        model.stop()
        coordinator?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Status item

    /// Re-renders the status item whenever a value it reads changes.
    private func observe() {
        withObservationTracking { renderStatusItem() } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func renderStatusItem() {
        guard let button = statusItem.button else { return }
        let update = availableUpdate
        let label = "CamNotch" + (update.map { ", " + trf("update %@ available", $0) } ?? "")
        let image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: label)
        image?.isTemplate = true
        button.image = update != nil ? image.map(CamMenus.withUpdateDot) : image
        button.toolTip = label
        button.setAccessibilityLabel(label)
        _ = shell.language   // menus and Settings labels follow a language change
        statusItem.menu = statusMenu()   // left and right click both open it
        NSApp.mainMenu = applicationMenu()
        settings?.refreshLabels()
    }

    private var availableUpdate: String? {
        let snapshot = shell.updates.snapshot
        return snapshot.phase == .available ? snapshot.version : nil
    }

    private var menuActions: CamMenus.Actions {
        CamMenus.Actions(target: self, settings: #selector(openSettings), checkForUpdates: #selector(checkForUpdates),
                         about: #selector(about), openUpdates: #selector(openUpdates))
    }

    /// Any click opens it: the notch actions, then CamKit's Settings…, Check for Updates…, About and Quit.
    private func statusMenu() -> NSMenu {
        // The File Tray without dragging (keyboard, VoiceOver): an empty tray has no page in the notch to add from.
        CamMenus.statusMenu(appName: "CamNotch", availableUpdate: availableUpdate, actions: menuActions,
                            leading: [CamMenus.item(tr("Add Files…"), action: #selector(addFiles), target: self)])
    }

    /// The menu bar shown while a CamNotch window is active: the app menu, Edit for text fields, and Window.
    private func applicationMenu() -> NSMenu { CamMenus.mainMenu(appName: "CamNotch", actions: menuActions) }

    @objc private func openSettings() { showSettings(nil) }
    @objc private func addFiles() { CamMenus.bringToFront(); model.chooseFiles() }
    @objc private func openUpdates() { showSettings(.updates) }
    @objc private func checkForUpdates() {
        showSettings(.updates)
        shell.updates.check()
    }
    @objc private func about() {
        CamAbout.show(tagline: tr("A native notch for live activities, alerts and quick tools, on this Mac only."),
                      link: CamAppIdentity.camNotch.repositoryURL)
    }

    // MARK: Windows

    /// Shows Settings at `pane`, or at the last pane shown. The window is CamKit's, the same as every Cam app's.
    func showSettings(_ pane: SettingsPane?) {
        let settings = self.settings ?? makeSettings()
        if let pane { settings.select(pane.rawValue) }
        CamMenus.bringToFront()
        settings.window.makeKeyAndOrderFront(nil)
    }

    private func makeSettings() -> CamSettingsWindow {
        let panes = SettingsPane.allCases.map { pane in CamSettingsWindow.Pane(id: pane.rawValue, symbol: pane.symbol) { pane.title } }
        // A pane remembered from an older version (Media) may no longer exist.
        let stored = (UserDefaults.standard.string(forKey: "settingsPane").flatMap(SettingsPane.init(rawValue:)) ?? .general).rawValue
        let settings = CamSettingsWindow(name: "CamNotch", panes: panes, selected: stored) { [model, shell] id in
            SettingsPaneView(model: model, shell: shell, pane: SettingsPane(rawValue: id) ?? .general)
        }
        settings.onClose = { UserDefaults.standard.set($0, forKey: "settingsPane") }
        self.settings = settings
        return settings
    }

    private func showOnboarding() {
        let view = OnboardingView(model: model) { [weak self] in self?.onboardingWindow?.close() }
        let window = makeWindow(view, title: tr("Welcome to CamNotch"), size: NSSize(width: 560, height: 460), autosave: nil)
        onboardingWindow = window
        CamMenus.bringToFront()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(_ view: some View, title: String, size: NSSize, autosave: String?) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.isReleasedWhenClosed = false
        window.setContentSize(size)
        window.center()
        if let autosave { window.setFrameAutosaveName(autosave) }
        return window
    }

}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(addFiles) ? model.trayAvailable : true
    }
}

