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
        button.image = update != nil ? image.map(Self.withDot) : image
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

    /// The symbol with a dot at its top right, cut out of the mark so it reads at menu bar size. Still a template.
    private static func withDot(_ symbol: NSImage) -> NSImage {
        let size = symbol.size
        let image = NSImage(size: size, flipped: false) { rect in
            symbol.draw(in: rect)
            let d = size.width * 0.30, gap = size.width * 0.07
            let dot = NSRect(x: size.width - d, y: size.height - d, width: d, height: d)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -gap, dy: -gap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = symbol.accessibilityDescription
        return image
    }

    private func statusMenu() -> NSMenu {
        let menu = NSMenu()
        if let version = availableUpdate {
            menu.addItem(item(trf("Update to %@…", version), #selector(openUpdates)))
            menu.addItem(.separator())
        }
        // The File Tray without dragging (keyboard, VoiceOver): an empty tray has no page in the notch to add from.
        menu.addItem(item(tr("Add Files…"), #selector(addFiles)))
        menu.addItem(.separator())
        menu.addItem(item(tr("Settings…"), #selector(openSettings), key: ","))
        menu.addItem(item(tr("Check for Updates…"), #selector(checkForUpdates)))
        menu.addItem(item(tr("About CamNotch"), #selector(about)))
        menu.addItem(.separator())
        menu.addItem(item(tr("Quit CamNotch"), #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        return menu
    }

    // MARK: Menus

    private func item(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = .command,
                      target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target ?? self
        // macOS adds a symbol on its own to some items (a gear on Settings…); Cam apps keep the list text-only.
        if #available(macOS 27, *) { item.preferredImageVisibility = .hidden }
        return item
    }

    /// The menu bar shown while a CamNotch window is active: the app menu, Edit for text fields, and Window.
    private func applicationMenu() -> NSMenu {
        let root = NSMenu()
        let app = NSMenu(title: "CamNotch")
        app.addItem(item(tr("About CamNotch"), #selector(about)))
        app.addItem(item(tr("Check for Updates…"), #selector(checkForUpdates)))
        app.addItem(.separator())
        app.addItem(item(tr("Settings…"), #selector(openSettings), key: ","))
        app.addItem(.separator())
        app.addItem(item(tr("Quit CamNotch"), #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        let edit = NSMenu(title: tr("Edit"))
        for (title, action, key) in [(tr("Undo"), Selector(("undo:")), "z"), (tr("Redo"), Selector(("redo:")), "Z"),
                                     (tr("Cut"), #selector(NSText.cut(_:)), "x"), (tr("Copy"), #selector(NSText.copy(_:)), "c"),
                                     (tr("Paste"), #selector(NSText.paste(_:)), "v"),
                                     (tr("Select All"), #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))   // nil target: the focused field
        }
        let window = NSMenu(title: tr("Window"))
        window.addItem(NSMenuItem(title: tr("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        for submenu in [app, edit, window] {
            let holder = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            root.addItem(holder)
        }
        return root
    }

    @objc private func openSettings() { showSettings(nil) }
    @objc private func addFiles() { bringToFront(); model.chooseFiles() }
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
        bringToFront()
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
        bringToFront()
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

    /// A menu bar app is not active by itself, and cooperative `activate()` is refused while another app is frontmost,
    /// so this asks to be frontmost. The protocol call avoids the deprecation warning.
    private func bringToFront() {
        (NSApp as LegacyActivation).activate(ignoringOtherApps: true)
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action == #selector(addFiles) ? model.trayAvailable : true
    }
}

@MainActor protocol LegacyActivation { func activate(ignoringOtherApps: Bool) }
extension NSApplication: LegacyActivation {}
