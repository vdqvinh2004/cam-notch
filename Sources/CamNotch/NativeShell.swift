import AppKit
import QuartzCore
import SwiftUI
import Observation
import CamNotchCore

extension AppModel {
    /// The first event from its lead time until it ends, when the calendar is connected.
    var liveEvent: CalendarEntry? {
        guard calendar.authorized, !calendar.selectionInvalid, notices.canPresent(.calendar) else { return nil }
        return calendar.entries.first {
            LiveEvent.isLive(start: $0.start, end: $0.end, allDay: $0.allDay, now: minute, leadMinutes: noticePreferences.calendarLeadMinutes)
        }
    }
}

@MainActor @Observable
final class PanelPresentation {
    var expanded = false
    var pinned = false
    private(set) var pointerInside = false
    /// The pointer is over the detached second activity: hovering it opens that activity's page, not the first one's.
    var bubbleHovered = false
    /// A compact wing's content width as last laid out, for the activity kind that showed it.
    struct WingMeasure: Equatable { let kind: String; let width: CGFloat }
    /// The leading content untruncated, and the trailing content.
    var leadingMeasure: WingMeasure?
    var trailingMeasure: WingMeasure?
    /// The page last chosen. `page(in:)` is what shows: a page whose activity ended falls back to the first one.
    var tab: ActivityTab = .weather
    /// Which way the content slides when the page changes.
    private(set) var tabForward = true
    /// Files are being dragged over the island: the File Tray page shows as the drop target even while it is empty.
    var receivingFiles = false
    /// The island's animated size. The window around it is resized only when an animation starts and when it settles.
    var silhouette = CGSize.zero
    /// Extra width the window gives the detached second activity, set by the controller with the window frame.
    var bubbleExtra: CGFloat = 0
    /// How far the island's centre sits from the camera's, animated by the controller with the silhouette: negative while
    /// only the leading wing is open.
    var islandShift: CGFloat = 0
    /// How far the window's centre sits from the camera's (less the bubble's room), set with the window frame: at rest the
    /// window follows the shifted island, so its clear part does not cover the menu bar icons beside it.
    var windowShift: CGFloat = 0
    /// A full-screen app fills this display; with Hide in full-screen apps on, the island stays away.
    var fullScreen = false
    /// The system appearance, not the island's own dark scheme: the key line is drawn only in Dark Mode, as on the Dynamic Island.
    var darkAppearance = false
    enum Live: Equatable {
        case call(Date), recording(Date), transfer(UUID), capture(Date), media(MediaIdentity), event(String), files(Int)
        /// The expanded page that shows this activity: those without their own share the Live page.
        var tab: ActivityTab {
            switch self {
            case .media: .media
            case .event: .calendar
            case .files: .files
            case .call, .recording, .transfer, .capture: .live
            }
        }
        /// One hidden activity per kind.
        var kind: String {
            switch self {
            case .call: "call"
            case .recording: "recording"
            case .transfer: "transfer"
            case .capture: "capture"
            case .media: "media"
            case .event: "event"
            case .files: "files"
            }
        }
    }
    /// A paused track stays a live activity this long, so pausing does not pull the player from under the pointer.
    static let pausedGrace: TimeInterval = 5 * 60
    private var hidden: [String: Live] = [:]
    /// Every live activity in priority order, hidden ones included: a call, screen recording, a transfer, microphone or
    /// camera use, then the next event and the track (an event about to start outranks the track, one under way does not),
    /// then held files.
    private func candidates(in model: AppModel) -> [Live] {
        let preferences = model.preferences, capture = model.capture
        var all: [Live] = []
        let call = preferences.callActivity ? capture.call : nil
        if let call { all.append(.call(call.since)) }
        if preferences.screenActivity, let since = capture.screenSince { all.append(.recording(since)) }
        if preferences.transferActivity, let transfer = model.transfers.current { all.append(.transfer(transfer.id)) }
        if preferences.captureActivity, call == nil, let since = capture.captureSince { all.append(.capture(since)) }
        let media = model.media
        let track: Live? = preferences.mediaActivity && media.status == .ready && model.notices.canPresent(.media)
            && (media.snapshot.playing || media.pausedSince.map { model.minute.timeIntervalSince($0) < Self.pausedGrace } == true)
            ? .media(media.snapshot.identity) : nil
        let event = preferences.eventActivity ? model.liveEvent : nil
        if let event, event.start > model.minute {
            all.append(.event(event.id)); if let track { all.append(track) }
        } else {
            if let track { all.append(track) }; if let event { all.append(.event(event.id)) }
        }
        if !model.trayItems.isEmpty { all.append(.files(model.trayItems.count)) }
        return all
    }
    /// The live activities the closed island may show: hiding one (swipe up, Escape) keeps it out until it changes.
    func lives(in model: AppModel) -> [Live] { candidates(in: model).filter { hidden[$0.kind] != $0 } }
    func live(in model: AppModel) -> Live? { lives(in: model).first }
    /// The expanded island's pages: every running activity that has one, in priority order, then the weather. A hidden
    /// activity keeps its page, so held files stay reachable.
    func pages(in model: AppModel) -> [ActivityTab] {
        var pages: [ActivityTab] = []
        for tab in candidates(in: model).compactMap(\.tab) where !pages.contains(tab) { pages.append(tab) }
        if receivingFiles, !pages.contains(.files) { pages.append(.files) }
        return pages + [.weather]
    }
    func page(in model: AppModel) -> ActivityTab {
        if let alert = alertTab(in: model) { return alert }
        let pages = pages(in: model)
        return pages.contains(tab) ? tab : pages[0]
    }
    /// The track's progress runs round the compact island while the player is the live activity; expanded has its scrubber.
    func showsTrackProgress(in model: AppModel) -> Bool {
        guard !expanded, model.notices.current == nil, model.media.status == .ready, model.media.snapshot.duration > 0,
              case .media = live(in: model) else { return false }
        return true
    }
    /// The second activity, shown as a bubble beside the island when the owner allows two at once.
    func secondary(in model: AppModel) -> Live? {
        return lives(in: model).dropFirst().first
    }
    /// The most a wing may take: 160 points (a third of the menu bar beside the camera when that is less), so a long name
    /// is cut short with an ellipsis and the island stays compact. A third of a 15-inch menu bar (250 points) read as too long.
    var wingRoom: CGFloat = .infinity
    /// The closed island's wings beside the camera, by the island's rule: each fits what it shows, as measured, 12 pt on
    /// both sides, with no size set per kind, up to `wingRoom`, past which the name is cut short. Until its content is
    /// measured (the first frame) a wing is closed; an empty side stays closed. A second activity does not
    /// shrink the first, as it would on the iPhone: it is added as the bubble. A compact notice takes the wings for its
    /// duration, as the activity's own would.
    func wings(in model: AppModel) -> (leading: CGFloat, trailing: CGFloat) {
        guard let kind = wingKind(in: model) else { return (0, 0) }
        func fit(_ measure: WingMeasure?) -> CGFloat {
            guard let measure, measure.kind == kind, measure.width > 0 else { return 0 }
            return min(wingRoom, measure.width + 24)
        }
        return (fit(leadingMeasure), fit(trailingMeasure))
    }
    /// The notice shown in the closed island's wings rather than as a row below it.
    func compactNotice(in model: AppModel) -> Notice? { model.notices.current.flatMap { $0.compact ? $0 : nil } }
    /// What the wings show, as their measures are keyed: a compact notice, else the activity while no notice shows.
    func wingKind(in model: AppModel) -> String? {
        if let notice = model.notices.current { return notice.compact ? notice.wingKey : nil }
        return live(in: model)?.kind
    }
    /// The activities the Live page lists, hidden ones included (as `pages`).
    func liveRows(in model: AppModel) -> [Live] { candidates(in: model).filter { $0.tab == .live } }
    /// Running activities past the island and the bubble.
    func overflow(in model: AppModel) -> Int { max(0, lives(in: model).count - 2) }
    /// Extra width beside the camera for the closed island's wings.
    func restingExtra(in model: AppModel) -> CGFloat { let wings = wings(in: model); return wings.leading + wings.trailing }
    /// The page a notice leads to, if any.
    func noticeTab(in model: AppModel) -> ActivityTab? {
        switch model.notices.current?.kind {
        case .calendar: .calendar
        case .media: .media
        default: nil
        }
    }
    /// A notice about an activity that has a page (a new track, an event milestone) shows that page for the notice's duration,
    /// like a Live Activity alert on the Dynamic Island; other notices keep their row below the closed island.
    func alertTab(in model: AppModel) -> ActivityTab? {
        guard !expanded, let tab = noticeTab(in: model), pages(in: model).contains(tab) else { return nil }
        return tab
    }
    /// The workspace shows: expanded by the owner, or briefly by an alert.
    func showsWorkspace(in model: AppModel) -> Bool { expanded || alertTab(in: model) != nil }
    /// A click or tap anywhere on the closed island, as on the Dynamic Island: the notice's or activity's page, the app of an
    /// activity without one, or the island itself when nothing is live.
    func activate(in model: AppModel) {
        guard pointerBlocked?() != true else { return }
        if let notice = model.notices.current {
            if let tab = noticeTab(in: model) { expand(tab: tab) }
            else if let url = notice.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        else if let live = live(in: model) { open(live, in: model) }
        else { expand() }
    }
    /// Returns false when there was no notice or activity to dismiss.
    @discardableResult func dismiss(in model: AppModel) -> Bool {
        var dismissed = true
        if let notice = model.notices.current { model.notices.dismiss(id: notice.id) }
        else if let live = live(in: model) { hidden[live.kind] = live }
        else { dismissed = false }
        collapse()
        return dismissed
    }
    /// What clicking an activity without its own page does: bring the calling or recording app forward, or show the file.
    func open(_ live: Live, in model: AppModel) {
        switch live {
        case .call: if let app = model.capture.callApp { AppIdentity.activate(app) }
        case .capture: if let app = model.capture.state.microphone.first { AppIdentity.activate(app) }
        case .transfer: if let url = model.transfers.current?.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case .media, .event, .files: expand(tab: live.tab)
        case .recording: return
        }
    }
    @ObservationIgnored var layout: (() -> Void)?
    /// Trackpad haptic for a change the finger on the trackpad causes but does not already feel as a click; the controller
    /// checks the owner's preference.
    @ObservationIgnored var feedback: (() -> Void)?
    /// True while the pointer must not open the island (Mission Control); set by the panel controller.
    @ObservationIgnored var pointerBlocked: (() -> Bool)?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    func expand(tab: ActivityTab? = nil, pinned: Bool = true) {
        hoverTask?.cancel()
        if let tab { self.tab = tab }
        self.pinned = pinned
        expanded = true
        layout?()
    }
    func collapse() {
        hoverTask?.cancel(); pinned = false; expanded = false; layout?()
    }
    func hover(_ inside: Bool, enabled: Bool, tab: ActivityTab?) {
        pointerInside = inside
        hoverTask?.cancel()
        guard !pinned, inside ? (enabled && tab != nil) : expanded else { return }
        hoverTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(inside ? 220 : 180)) } catch { return }
            guard let self, !self.pinned else { return }
            let opening = inside && !self.expanded
            if inside, let tab { self.tab = tab }
            self.expanded = inside
            self.layout?()
            if opening { self.feedback?() }
        }
    }
    /// Content, the error line and the page dots, inside the expanded island below the camera band.
    func workspaceHeight(for model: AppModel) -> CGFloat {
        ActivityLayout.bodyHeight(page(in: model), model: model, liveRows: liveRows(in: model).count) + IslandWorkspace.chrome + (model.error == nil ? 0 : 28)
    }
    /// Shows a page, sliding the way it lies from the current one.
    func show(_ tab: ActivityTab, in model: AppModel) {
        let pages = pages(in: model)
        if let old = pages.firstIndex(of: page(in: model)), let new = pages.firstIndex(of: tab), old != new { tabForward = new > old }
        self.tab = tab
        layout?()
    }
    /// Returns false when there is only one page, so nothing changed.
    @discardableResult func cycle(_ step: Int, in model: AppModel) -> Bool {
        let pages = pages(in: model)
        guard pages.count > 1 else { return false }
        let index = pages.firstIndex(of: page(in: model)) ?? 0
        tab = pages[(index + step + pages.count) % pages.count]
        tabForward = step > 0
        layout?()
        return true
    }
    func resetHover() { hoverTask?.cancel(); pointerInside = false; bubbleHovered = false }
    func stop() { resetHover(); layout = nil }
}

final class NotchPanel: NSPanel {
    var escape: (() -> Void)?
    /// ← / → with nothing focused that takes them: the previous or next activity.
    var arrow: ((Int) -> Void)?
    /// Returns true when a trackpad gesture was taken by the notch.
    var scroll: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, scroll?(event) == true { return }
        super.sendEvent(event)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        switch event.keyCode {
        case 53: escape?()
        case 123 where plain: arrow?(-1)
        case 124 where plain: arrow?(1)
        default: super.keyDown(with: event)
        }
    }
}

/// The camera cutout at rest: a click or tap there opens the island, since touch has no hover.
private final class CameraClickView: NSView {
    var clicked: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { clicked?() }
}

/// Owner of the notch's tracking areas: entering the camera or the island starts pointer-move monitoring.
private final class PointerArming: NSResponder {
    var entered: (() -> Void)?
    override func mouseEntered(with event: NSEvent) { entered?() }
}

@MainActor
final class NotchPanelController {
    let screen: NSScreen
    let panel: NotchPanel
    let presentation = PanelPresentation()
    private let model: AppModel
    private let gap: CGFloat
    private let topHeight: CGFloat
    private let detached: Bool
    private var displayLink: CADisplayLink?
    private var destination = CGSize.zero
    private var position = CGSize.zero
    private var windowSize = CGSize.zero
    private var windowExtra: CGFloat = 0
    /// The island's centre less the camera's: sprung with the size, so the closing wing slides instead of jumping.
    private var shift: (position: CGFloat, destination: CGFloat, velocity: CGFloat) = (0, 0, 0)
    /// Room the window keeps on both sides for the shifted island while it moves; zero at rest.
    private var windowLean: CGFloat = 0
    /// The shift the window is centred on: the island's at rest, zero while it moves.
    private var windowOffset: CGFloat = 0
    private var velocity = CGVector.zero
    private var lastFrameTime: CFTimeInterval = 0
    private var closing = false
    private var pointerMonitors: [Any] = []
    /// Pointer-move monitors, installed only while the pointer is over the camera or the island (or the island is open).
    private var moveMonitors: [Any] = []
    /// Transparent, over the camera cutout only (no menu item can sit there): its tracking area says when to start
    /// watching pointer moves, so moving the pointer elsewhere never wakes the app.
    private var cameraSentinel: NSPanel?
    private let arming = PointerArming()
    private var cameraHovered = false
    private var overlayRead: (at: Date, windows: [FullScreenDetection.Window])?
    private var stopped = false
    private var swipe = SwipeRecognizer()
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var appearanceObservation: NSKeyValueObservation?
    private var spaceObservers: [NSObjectProtocol] = []
    private lazy var fullScreenScheduling = FullScreenScheduling(
        check: { [weak self] in self?.checkFullScreen() },
        clear: { [weak self] in if self?.presentation.fullScreen == true { self?.presentation.fullScreen = false } })
    /// Notices suspended (screen sharing, sleep) or a full-screen app the owner keeps the island away from.
    private var away: Bool { model.noticesSuspended || (model.preferences.hideInFullScreen && presentation.fullScreen) }
    private var expandedWidth: CGFloat { min(screen.frame.width, max(520, gap + 150)) }

    init(screen: NSScreen, model: AppModel) {
        self.screen = screen
        self.model = model
        let measuredGap = (screen.auxiliaryTopRightArea?.minX ?? 0) - (screen.auxiliaryTopLeftArea?.maxX ?? 0)
        detached = !(measuredGap > 40 && measuredGap < 400)
        gap = detached ? 12 : measuredGap
        topHeight = max(32, screen.safeAreaInsets.top)
        presentation.wingRoom = min(160, max(120, (min(screen.auxiliaryTopLeftArea?.width ?? .infinity, screen.auxiliaryTopRightArea?.width ?? .infinity,
                                                       (screen.frame.width - gap) / 2) / 3).rounded(.down)))
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "CamNotch — \(screen.localizedName)"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.animationBehavior = .none
        let host = NSHostingView(rootView: NotchView(model: model, presentation: presentation, gap: gap, topHeight: topHeight,
                                                     detached: detached, expandedWidth: expandedWidth))
        host.sizingOptions = [] // The panel, not SwiftUI's ideal content size, owns the animated bounds.
        panel.contentView = host
        presentation.layout = { [weak self] in self?.layout() }
        presentation.pointerBlocked = { [weak self] in self.map { $0.pointerBlocked(at: NSEvent.mouseLocation) } ?? false }
        presentation.feedback = { [weak self] in self?.haptic() }
        panel.scroll = { [weak self] event in self?.handleScroll(event) ?? false }
        panel.escape = { [weak self] in
            guard let self else { return }
            if presentation.expanded { presentation.collapse() } else { presentation.dismiss(in: model) }
        }
        panel.arrow = { [weak self] step in
            guard let self, presentation.expanded else { return }
            presentation.cycle(step, in: model)
        }
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial]) { [weak self] app, _ in
            let dark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            MainActor.assumeIsolated { self?.presentation.darkAppearance = dark }
        }
        watchPointer()
        watchFullScreen()
        observeVisibility()
    }

    // A Space or app switch is when a full-screen window comes or goes; check again once its animation has ended. Only
    // while Hide in full-screen apps is on: layout() passes the preference on, which also makes the first check.
    private func watchFullScreen() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            spaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fullScreenScheduling.switched() }
            })
        }
    }
    /// System overlays the pointer can meet at the notch, read at most twice a second while the pointer moves or the
    /// island is about to move: windows at the Dock's layer and above (core graphics coordinates).
    private func overlays() -> [FullScreenDetection.Window] {
        let now = Date()
        if let last = overlayRead, now.timeIntervalSince(last.at) < 0.5 { return last.windows }
        let floor = Int(CGWindowLevelForKey(.dockWindow))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.compactMap { info -> FullScreenDetection.Window? in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer >= floor, let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            return FullScreenDetection.Window(layer: layer, ownerPID: pid, bounds: bounds)
        }
        overlayRead = (now, windows)
        return windows
    }

    /// Core Graphics coordinates: origin at the top left of the main display.
    private func cg(_ rect: CGRect) -> CGRect {
        let main = NSScreen.screens.first?.frame.height ?? screen.frame.height
        return CGRect(x: rect.minX, y: main - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Mission Control slides the desktops bar under the notch and redraws the screen: a hover there would open the island
    /// mid-transition, and the spring would run out of step with it.
    private func missionControlShown() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else { return false }
        return FullScreenDetection.missionControl(on: cg(screen.frame), windows: overlays(), dockPID: dock,
                                                  dockLayer: Int(CGWindowLevelForKey(.dockWindow)))
    }

    /// The pointer cannot reach the island: Mission Control shows, or another app's window above the island takes the
    /// pointer there (the ⌘⇧5 screenshot overlay, which would otherwise capture an island opened under it).
    /// Only macOS's own overlays count: a third-party click-through overlay (a dimmer, another notch app) must not
    /// switch hover off.
    private func pointerBlocked(at point: CGPoint) -> Bool {
        missionControlShown() || FullScreenDetection.covers(cg(CGRect(origin: point, size: .zero)).origin,
                                                            windows: overlays().filter { Self.isSystem($0.ownerPID) },
                                                            ownPID: ProcessInfo.processInfo.processIdentifier, above: panel.level.rawValue)
    }

    private static var systemProcesses: [Int32: Bool] = [:]
    /// The process runs from /System or /usr (screencapture has no bundle, so its path is read).
    private static func isSystem(_ pid: Int32) -> Bool {
        if let known = systemProcesses[pid] { return known }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
        let system = path.hasPrefix("/System/") || path.hasPrefix("/usr/")
        if systemProcesses.count > 256 { systemProcesses.removeAll() } // pids are reused; keep the table small
        systemProcesses[pid] = system
        return system
    }

    private func checkFullScreen() {
        guard !stopped else { return }
        let main = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let display = CGRect(x: screen.frame.minX, y: main - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.compactMap { info -> FullScreenDetection.Window? in
            guard let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  let layer = info[kCGWindowLayer as String] as? Int, let pid = info[kCGWindowOwnerPID as String] as? Int32 else { return nil }
            return FullScreenDetection.Window(layer: layer, ownerPID: pid, bounds: bounds)
        }
        let full = FullScreenDetection.fills(display, windows: windows, ownPID: ProcessInfo.processInfo.processIdentifier,
                                             menuBarLayer: Int(CGWindowLevelForKey(.mainMenuWindow)), housing: topHeight) {
            AccessibilityAccess.isFullScreen(pid: $0.ownerPID, bounds: $0.bounds)
        }
        if presentation.fullScreen != full { presentation.fullScreen = full }
    }

    // A hidden NSHostingView is not responsible for waking its own window.
    private func observeVisibility() {
        guard !stopped else { return }
        withObservationTracking {
            layout()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeVisibility() }
        }
    }

    func layout(animated: Bool = true) {
        guard !stopped else { return }
        fullScreenScheduling.setEnabled(model.preferences.hideInFullScreen)
        // Without the auxiliary behaviour macOS keeps the panel out of full-screen Spaces.
        let behavior: NSWindow.CollectionBehavior = model.preferences.hideInFullScreen
            ? [.canJoinAllSpaces, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        if panel.collectionBehavior != behavior { panel.collectionBehavior = behavior; cameraSentinel?.collectionBehavior = behavior }
        // Read once per pass: nothing below changes the activities before the bubble reads them again.
        let lives = presentation.lives(in: model), live = lives.first
        let notice = model.notices.current != nil
        let cameraEnabled = !detached && model.preferences.expandOnHover && !away
        let resting = !notice && live == nil && !presentation.pinned
        let cameraPeek = cameraEnabled && resting && cameraHovered
        let visible = !away && (notice || live != nil || cameraPeek || (presentation.expanded && presentation.pinned))
        let seed = CGSize(width: min(screen.frame.width, detached ? 32 : gap), height: min(screen.frame.height, detached ? 12 : topHeight))
        closing = !visible
        panel.ignoresMouseEvents = closing
        if closing {
            presentation.resetHover()
            if presentation.expanded { presentation.collapse() }
            shift.destination = 0
            guard panel.isVisible else { return }
            destination = seed
        } else {
            let expanded = presentation.showsWorkspace(in: model)
            let compactNotice = presentation.compactNotice(in: model) != nil
            let noticeRow = notice && !compactNotice && !expanded
            // Over the bubble only the bubble grows: a growing island would push the bubble from under the pointer.
            let hover = ((presentation.pointerInside && !presentation.bubbleHovered) || cameraPeek) && !expanded
            let wings = presentation.wings(in: model)
            let restingWidth = gap + (wings.leading + wings.trailing) // as restingExtra, so the sum is bit-identical
            let winged = live != nil || compactNotice
            shift.destination = !expanded && !noticeRow && winged ? (wings.trailing - wings.leading) / 2 : 0
            let width = expanded ? expandedWidth : (noticeRow ? max(320, restingWidth) : (winged ? restingWidth : gap + 28)) + (hover ? 18 : 0)
            // The camera cutout covers the island's top `topHeight` points (safeAreaInsets.top, which follows the display's
            // scaled resolution); the progress line needs its own strip below it to stay visible.
            let progressStrip: CGFloat = !detached && presentation.showsTrackProgress(in: model) ? 4 : 0
            let height = topHeight + (expanded ? presentation.workspaceHeight(for: model) : 0) + (noticeRow ? 64 : 0) + (hover ? 3 : 0) + progressStrip
            destination = CGSize(width: min(screen.frame.width, width), height: min(screen.frame.height, height))
            if !panel.isVisible { setWindow(seed); apply(seed); panel.orderFrontRegardless() }
        }
        // The second activity sits to the right of the island; the window widens on that side only.
        let bubble = !closing && !presentation.expanded && !notice && lives.count > 1
        let extra = bubble ? NotchView.bubbleDiameter(topHeight) + 6 : 0
        // The window grows at once to hold a shifted island and shrinks only when the motion settles.
        let covered = { (x: CGFloat) in abs(x - self.windowOffset) <= self.windowLean + 0.5 }
        if extra != windowExtra || !covered(shift.position) || !covered(shift.destination) { windowExtra = extra; setWindow(windowSize, force: true) }
        guard animated, !model.noticesSuspended, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { settle(); return }
        guard displayLink == nil, position != destination || shift.position != shift.destination || closing else { return }
        // Mission Control redraws the panel out of step with the spring (an island open before it, then left, shrank in
        // jerks): there the island takes its new size at once.
        if missionControlShown() { settle(); return }
        // Make room for the whole motion once, so no frame waits on a window resize.
        setWindow(CGSize(width: max(windowSize.width, bounded(destination).width), height: max(windowSize.height, bounded(destination).height)))
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        lastFrameTime = CACurrentMediaTime()
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    // The only source of hover. SwiftUI's hover reports an exit while the window is resized under a still pointer, so
    // read-only pointer-move monitors (no permission; unlike an event tap they cannot intercept input) compare the pointer
    // with the camera and the island's current outline in screen coordinates. A global move monitor wakes the app for every
    // pointer move anywhere (60–120 a second while the mouse is in use), so it is armed only by tracking areas: the island's
    // own window and, since a hidden panel cannot track, a transparent window over the camera cutout. Drags stay watched
    // always (files dragged to the camera open the tray); they are rare.
    private func watchPointer() {
        arming.entered = { [weak self] in self?.armPointer(); self?.samplePointer() }
        let track = { (view: NSView) in
            view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                owner: self.arming))
        }
        if let host = panel.contentView { track(host) }
        if !detached {
            let sentinel = NSPanel(contentRect: CGRect(x: screen.frame.midX - gap / 2, y: screen.frame.maxY - topHeight, width: gap, height: topHeight),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            sentinel.isOpaque = false
            sentinel.backgroundColor = .clear
            sentinel.hasShadow = false
            sentinel.level = panel.level
            sentinel.ignoresMouseEvents = false // a clear window would otherwise let the pointer through untracked
            sentinel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            sentinel.isReleasedWhenClosed = false
            let camera = CameraClickView()
            camera.clicked = { [weak self] in
                guard let self, !self.away else { return }
                self.presentation.activate(in: self.model)
            }
            sentinel.contentView = camera
            sentinel.setAccessibilityElement(false)
            track(sentinel.contentView!)
            sentinel.orderFrontRegardless()
            cameraSentinel = sentinel
        }
        if let drag = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.samplePointer() }
        }) { pointerMonitors.append(drag) }
        // Every press marks where a drag would start, so a release counts as a drag only if the drag board changed since.
        let press = { [weak self] in MainActor.assumeIsolated { self?.dragChangeCount = NSPasteboard(name: .drag).changeCount } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in press() }) {
            pointerMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in press(); return event }) {
            pointerMonitors.append(local)
        }
        // Like the Dynamic Island, a click anywhere else closes the expanded island. A global monitor sees only clicks
        // outside this app's windows; a click that started a drag (a file on its way to the tray) does not count.
        if let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.presentation.expanded,
                      NSPasteboard(name: .drag).changeCount == self.dragChangeCount else { return }
                self.presentation.collapse()
            }
        }) { pointerMonitors.append(outside) }
    }

    private func armPointer() {
        guard moveMonitors.isEmpty, !stopped else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.samplePointer() }
        }) { moveMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.samplePointer() }
            return event
        }) { moveMonitors.append(local) }
    }
    private func disarmPointer() {
        for monitor in moveMonitors { NSEvent.removeMonitor(monitor) }
        moveMonitors.removeAll()
    }

    /// `settling`: the outline changed under a still pointer. Only leaving counts then, so an activity that appears under a
    /// parked pointer does not open by itself.
    private func samplePointer(settling: Bool = false) {
        guard !stopped else { return }
        let point = NSEvent.mouseLocation
        // A pointer pushed against the top edge sits at y == maxY, which CGRect.contains excludes.
        func reaches(_ rect: CGRect) -> Bool { rect.insetBy(dx: 0, dy: -1).contains(point) }
        let size = presentation.silhouette
        let island = panel.isVisible && !closing
            ? CGRect(x: screen.frame.midX + presentation.islandShift - size.width / 2, y: panel.frame.maxY - size.height, width: size.width, height: size.height)
            : .null
        let cameraEnabled = !detached && model.preferences.expandOnHover && !away
        let overCamera = cameraEnabled && reaches(CGRect(x: screen.frame.midX - gap / 2, y: screen.frame.maxY - topHeight,
                                                         width: gap, height: topHeight))
        let overIsland = reaches(island)
        // The bubble: a circle beside the island's trailing edge, `bubbleExtra` wide with its 6 pt gap (see NotchView).
        let diameter = NotchView.bubbleDiameter(topHeight)
        let bubbleRight = island.maxX + presentation.bubbleExtra
        let overBubble = !island.isNull && presentation.bubbleExtra > 0 && presentation.secondary(in: model) != nil
            && reaches(CGRect(x: bubbleRight - diameter, y: panel.frame.maxY - (detached ? 4 : 3) - diameter, width: diameter, height: diameter))
        var camera = overCamera || (cameraHovered && overIsland)
        var inside = overCamera || overIsland || overBubble
        if settling && (camera || inside) { return }
        if (camera || inside) && !presentation.pointerInside && !cameraHovered && !presentation.expanded && pointerBlocked(at: point) {
            camera = false; inside = false
        }
        // Moving between the island and the bubble restarts the wait with the other activity's page (not once open: the
        // open island covers the bubble).
        if inside != presentation.pointerInside || (overBubble != presentation.bubbleHovered && !presentation.expanded) {
            let live = overBubble ? presentation.secondary(in: model) : presentation.live(in: model)
            presentation.bubbleHovered = overBubble
            // Files dragged to the camera open the File Tray as a drop target.
            if inside, overCamera, fileDragInProgress(), model.trayAvailable { presentation.expand(tab: .files, pinned: false) }
            else {
                presentation.hover(inside, enabled: model.preferences.expandOnHover && model.notices.current == nil,
                                   tab: live?.tab ?? (detached ? nil : presentation.tab))
            }
        } else if overBubble != presentation.bubbleHovered { presentation.bubbleHovered = overBubble }
        if camera != cameraHovered { cameraHovered = camera; layout() }
        // Open or under the pointer: watch moves (a drag opens the island without any tracking-area entry). Away from the
        // camera and the island with nothing open: stop until a tracking area sees the pointer again.
        // The bubble shares the island's window, so a pointer that came in over the bubble reaches the island with no new
        // tracking-area entry: moves stay watched while the pointer is anywhere over the window.
        let overWindow = panel.isVisible && reaches(panel.frame)
        if inside || camera || overWindow || presentation.expanded || presentation.pointerInside { armPointer() } else { disarmPointer() }
    }

    private func fileDragInProgress() -> Bool {
        let board = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 != 0 else { dragChangeCount = board.changeCount; return false }
        return board.changeCount != dragChangeCount && board.types?.contains(.fileURL) == true
    }

    // One action per trackpad swipe. In the expanded body only sideways swipes are taken, so lists keep vertical scrolling;
    // the file shelf scrolls sideways itself, so there only the header band switches activities.
    private func handleScroll(_ event: NSEvent) -> Bool {
        guard model.preferences.swipeGestures, event.hasPreciseScrollingDeltas, !closing else { return false }
        let expanded = presentation.expanded
        let inBody = expanded && event.locationInWindow.y < panel.frame.height - topHeight
        if inBody, presentation.page(in: model) == .files, !model.trayItems.isEmpty { return false }
        let direction = swipe.feed(began: event.phase.contains(.began),
                                   ended: event.phase.contains(.ended) || event.phase.contains(.cancelled),
                                   momentum: !event.momentumPhase.isEmpty,
                                   deltaX: Double(event.scrollingDeltaX), deltaY: Double(event.scrollingDeltaY),
                                   invertedFromDevice: event.isDirectionInvertedFromDevice)
        if let direction, !(inBody && (direction == .up || direction == .down)) { perform(direction, expanded: expanded) }
        return !inBody || abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
    }

    private func perform(_ direction: SwipeDirection, expanded: Bool) {
        guard !pointerBlocked(at: NSEvent.mouseLocation) else { return }
        switch (direction, expanded) {
        case (.down, false): presentation.expand(tab: presentation.live(in: model)?.tab ?? presentation.tab)
        case (.up, false): guard presentation.dismiss(in: model) else { return }
        case (.up, true): presentation.collapse()
        case (.left, true): guard presentation.cycle(1, in: model) else { return }
        case (.right, true): guard presentation.cycle(-1, in: model) else { return }
        case (.left, false), (.right, false):
            guard case .media = presentation.live(in: model) else { return }
            // As the owner asked: a swipe to the right plays the next track, to the left the previous one.
            let command: MediaCommand = direction == .right ? .nextTrack : .previousTrack
            guard model.media.snapshot.supports(command) else { return }
            model.media.send(command)
        case (.down, true): return
        }
        haptic()
    }

    private func haptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    // One critically damped spring for the silhouette. Retarget without losing velocity on a quick reversal.
    @objc private func step(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        let dt = max(0, time - lastFrameTime)
        lastFrameTime = time
        let speed = closing ? 32.0 : 25.0
        func advance(_ x: CGFloat, to goal: CGFloat, velocity v: inout CGFloat) -> CGFloat {
            let delta = x - goal, slope = v + speed * delta, decay = exp(-speed * dt)
            v = (v - speed * slope * dt) * decay
            return goal + (delta + slope * dt) * decay
        }
        let size = CGSize(width: advance(position.width, to: destination.width, velocity: &velocity.dx),
                          height: advance(position.height, to: destination.height, velocity: &velocity.dy))
        shift.position = advance(shift.position, to: shift.destination, velocity: &shift.velocity)
        if abs(size.width - destination.width) < 0.75 && abs(size.height - destination.height) < 0.75
            && abs(shift.position - shift.destination) < 0.75 && hypot(velocity.dx, velocity.dy) < 20 && abs(shift.velocity) < 20 { settle() }
        else { apply(size) }
    }
    private func bounded(_ size: CGSize) -> CGSize {
        CGSize(width: min(screen.frame.width, max(1, size.width)), height: min(screen.frame.height, max(1, size.height)))
    }
    private func apply(_ size: CGSize) {
        position = size
        let size = bounded(size)
        presentation.silhouette = size
        presentation.islandShift = shift.position
        // A spring retargeted with velocity can pass its goal: grow the window then, never shrink it mid-motion.
        if size.width > windowSize.width || size.height > windowSize.height {
            setWindow(CGSize(width: max(size.width, windowSize.width), height: max(size.height, windowSize.height)))
        }
    }
    private func setWindow(_ size: CGSize, force: Bool = false) {
        let size = bounded(size)
        // A clear window still takes clicks: at rest it hugs the island; only a moving island gets room on both sides.
        if displayLink != nil || shift.position != shift.destination {
            windowLean = max(windowLean + abs(windowOffset), abs(shift.position), abs(shift.destination))
            windowOffset = 0
        } else {
            windowLean = 0
            windowOffset = shift.position
        }
        let outer = CGSize(width: min(screen.frame.width, size.width + windowExtra + 2 * windowLean), height: size.height)
        guard size != windowSize || force,
              var frame = NotchGeometry.frame(screen: screen.frame, size: outer,
                                              centerX: screen.frame.midX + windowExtra / 2 + windowOffset) else { return }
        if detached { frame.origin.y -= min(4, screen.frame.height - size.height) }
        panel.setFrame(frame, display: true)
        windowSize = size
        if presentation.bubbleExtra != windowExtra { presentation.bubbleExtra = windowExtra }
        if presentation.windowShift != windowOffset { presentation.windowShift = windowOffset }
    }
    private func settle() {
        displayLink?.invalidate(); displayLink = nil; velocity = .zero
        shift.position = shift.destination; shift.velocity = 0
        if closing { panel.orderOut(nil) } else {
            apply(destination)
            setWindow(destination, force: true)
        }
        samplePointer(settling: true)
    }
    func stop() {
        stopped = true; displayLink?.invalidate(); displayLink = nil
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors.removeAll()
        disarmPointer()
        cameraSentinel?.close(); cameraSentinel = nil
        appearanceObservation = nil
        spaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }; spaceObservers = []
        fullScreenScheduling.stop()
        presentation.stop(); panel.close()
    }
}

@MainActor
final class NotchCoordinator {
    private let model: AppModel
    private var controllers: [CGDirectDisplayID: NotchPanelController] = [:]
    private var observer: NSObjectProtocol?

    init(model: AppModel) {
        self.model = model
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }
        rebuild()
    }
    func rebuild() {
        for controller in controllers.values { controller.stop() }
        controllers.removeAll()
        let screens = DisplayChoice.screens(mode: model.preferences.displayMode)
        for screen in screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 else { continue }
            controllers[id] = NotchPanelController(screen: screen, model: model)
        }
    }
    func show(_ tab: ActivityTab? = nil) {
        guard !model.noticesSuspended else { return }
        let target = controllers.values.first(where: { $0.screen.frame.contains(NSEvent.mouseLocation) }) ?? controllers.values.first
        target?.presentation.expand(tab: tab)
        target?.panel.makeKey()
    }
    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        for controller in controllers.values { controller.stop() }
        controllers.removeAll()
    }
}

struct NotchView: View {
    let model: AppModel
    @Bindable var presentation: PanelPresentation
    let gap: CGFloat
    let topHeight: CGFloat
    var detached = false
    var expandedWidth: CGFloat = 520
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func bubbleDiameter(_ topHeight: CGFloat) -> CGFloat { max(20, topHeight - 6) }
    /// The open island's bottom corners; shapes inside use `IslandWorkspace.innerRadius` to stay concentric with them.
    static let openRadius: CGFloat = 32


    var body: some View {
        let size = presentation.silhouette
        let extra = presentation.bubbleExtra
        island(size)
            .overlay(alignment: .topTrailing) {
                if extra > 0, let second = presentation.secondary(in: model) {
                    LiveBubble(live: second, model: model, presentation: presentation, diameter: Self.bubbleDiameter(topHeight))
                        .padding(.top, detached ? 4 : 3)
                        .offset(x: extra)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            // The window is wider on the right and may be centred off the camera; keep the gap over the camera.
            .offset(x: -extra / 2 + presentation.islandShift - presentation.windowShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .preferredColorScheme(.dark)
    }

    private func island(_ size: CGSize) -> some View {
        Group {
            let open = presentation.showsWorkspace(in: model)
            let noticeHeight: CGFloat = model.notices.current == nil || presentation.compactNotice(in: model) != nil || open ? 0 : 64
            let bodyHeight = max(0, size.height - topHeight - noticeHeight)
            let workspaceHeight = presentation.workspaceHeight(for: model)
            let reveal = min(1, bodyHeight / workspaceHeight)
            let compactWidth = gap + presentation.restingExtra(in: model)
            let entrance = min(1, max(0, (size.width - (detached ? 32 : gap)) / max(1, compactWidth - (detached ? 32 : gap))))
            let bottom = min(Self.openRadius, size.height / 2)
            let top: CGFloat = detached ? bottom : 0
            let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                               bottomTrailingRadius: bottom, topTrailingRadius: top)
            VStack(spacing: 0) {
                IslandHeader(presentation: presentation, model: model, gap: gap, reveal: reveal)
                    .frame(height: topHeight).opacity(entrance)
                if open || bodyHeight > 64 {
                    IslandWorkspace(model: model, presentation: presentation)
                        .frame(width: expandedWidth, height: workspaceHeight)
                        .opacity(max(0, (reveal - 0.35) / 0.65))
                        .frame(height: bodyHeight, alignment: .top).clipped()
                        .accessibilityHidden(!open)
                        .allowsHitTesting(open)
                }
                if let notice = model.notices.current, !notice.compact, !open {
                    NoticeView(notice: notice,
                               artwork: notice.kind == .media ? model.media.artworkImage : nil)
                        .frame(height: 64)
                        .opacity(min(1, max(0, (size.height - topHeight) / 64)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background {
                if !reduceTransparency {
                    Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.94))
                } else { Color.black }
            }
            // The Dynamic Island's key line: keeps the black island's edge visible over dark content. Clipped to its inner half.
            .overlay {
                if presentation.darkAppearance {
                    (detached ? AnyShape(shape) : AnyShape(IslandEdge(radius: bottom))).stroke(.white.opacity(0.14), lineWidth: 2)
                }
            }
            .overlay { if presentation.showsTrackProgress(in: model) { TrackProgressOutline(media: model.media.snapshot, tint: model.media.artworkTint ?? .white, outline: .island(radius: bottom)) } }
            .clipShape(shape)
            .overlay { if presentation.receivingFiles { shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
            .contentShape(shape)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard model.trayAvailable, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            model.addFiles(urls)
            presentation.expand(tab: .files)
            return true
        } isTargeted: { targeted in
            let receiving = targeted && model.trayAvailable
            if receiving, !presentation.receivingFiles { presentation.feedback?() } // felt while the finger still holds the drag
            presentation.receivingFiles = receiving
            if presentation.receivingFiles, presentation.page(in: model) != .files || !presentation.expanded {
                presentation.expand(tab: .files, pinned: presentation.pinned)
            } else if !targeted, !presentation.pinned, presentation.tab == .files { presentation.collapse() } // dragged away without dropping
        }
        .onExitCommand {
            if presentation.expanded { presentation.collapse() } else { presentation.dismiss(in: model) }
        }
    }
}

/// The band beside the camera. Compact: the live activity's two wings. Expanded: the activity's name and its one accessory,
/// with no navigation chrome (activities change by swipe, ← / →, the page dots or the context menu).
private struct IslandHeader: View {
    @Bindable var presentation: PanelPresentation
    let model: AppModel
    let gap: CGFloat
    let reveal: CGFloat

    var body: some View {
        let page = presentation.page(in: model)
        let open = presentation.showsWorkspace(in: model)
        let inset = 12 + 8 * reveal
        // Wings may differ in width (the island then sits off the camera's centre): the trailing side gets exactly what
        // lies right of the camera, from the animated size and shift, so the gap stays over the camera every frame.
        let trailingWidth = max(0, presentation.silhouette.width / 2 + presentation.islandShift - gap / 2 - inset)
        HStack(spacing: 0) {
            Group {
                if open {
                    // The workspace container is not an AX element of its own, so its actions live on this heading.
                    ActivityIdentity(tab: page, model: model).opacity(reveal)
                        .id(page).transition(.opacity)
                        .accessibilityActions {
                            Button(tr("Next activity")) { presentation.cycle(1, in: model) }
                            Button(tr("Previous activity")) { presentation.cycle(-1, in: model) }
                            Button(tr("Collapse notch")) { presentation.collapse() }
                            Button(tr("Open Settings")) { model.showSettings?(nil) }
                        }
                        // On the title only: on the whole body it turns every decorative leaf into a menu-bearing AX element.
                        .contextMenu {
                            ForEach(presentation.pages(in: model)) { tab in
                                Button { presentation.show(tab, in: model) } label: { Label(tab.title, systemImage: tab.symbol) }
                            }
                            Divider()
                            Button(tr("Collapse notch")) { presentation.collapse() }
                            Button(tr("Settings…")) { model.showSettings?(nil) }
                        }
                }
                else { CompactLeading(presentation: presentation, model: model) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: gap).accessibilityHidden(true)
            Group {
                if open {
                    ActivityAccessory(tab: page, model: model).opacity(reveal)
                        .id(page).transition(.opacity)
                } else { CompactTrailing(presentation: presentation, model: model) }
            }.frame(width: trailingWidth, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onTapGesture { if !presentation.expanded { presentation.activate(in: model) } } // buttons inside take their own clicks
        .animation(.easeInOut(duration: 0.2), value: page) // a crossfade, kept under Reduce Motion
        .padding(.horizontal, inset)
        .font(.caption.weight(.semibold)).buttonStyle(.plain)
    }
}

private struct CompactLeading: View {
    let presentation: PanelPresentation
    let model: AppModel

    var body: some View {
        let live = model.notices.current == nil ? presentation.live(in: model) : nil
        let detailTab = model.notices.current == nil ? live?.tab : presentation.noticeTab(in: model)
        if let notice = presentation.compactNotice(in: model) {
            // As an activity's name: the wing follows the untruncated width, measured on a hidden copy, up to its cap.
            NoticeLeading(notice: notice, model: model)
                .background {
                    NoticeLeading(notice: notice, model: model).fixedSize().hidden().accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            let measure = PanelPresentation.WingMeasure(kind: notice.wingKey, width: width.rounded(.up))
                            if presentation.leadingMeasure != measure { presentation.leadingMeasure = measure }
                        }
                }
                .accessibilityActions {
                    if let url = notice.url { Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                }
        } else if detailTab != nil || live != nil {
            Button {
                presentation.activate(in: model)
            } label: {
                Group {
                    if let live { LiveLeading(live: live, model: model) }
                    else { Image(systemName: detailTab?.symbol ?? "chevron.down").frame(width: 26, height: 26) }
                }.contentShape(Rectangle())
            }
            // The wing follows what this side would show untruncated ("FaceTime" needs less than a long title), up to the
            // kind's width, past which the name is cut with an ellipsis. A hidden copy measures it.
            .background {
                if let live {
                    LiveLeading(live: live, model: model).fixedSize().hidden().accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            let measure = PanelPresentation.WingMeasure(kind: live.kind, width: width.rounded(.up))
                            if presentation.leadingMeasure != measure { presentation.leadingMeasure = measure }
                        }
                }
            }
            .accessibilityLabel(live.map { LiveText.label($0, model: model) } ?? tr("Expand activity"))
            .accessibilityValue(live.map { LiveText.value($0, model: model) } ?? Text(verbatim: ""))
            // No visible Hide button: Escape, a swipe up and this action hide it.
            .accessibilityAction(named: tr("Hide activity")) { presentation.dismiss(in: model) }
        }
    }
}

private struct CompactTrailing: View {
    let presentation: PanelPresentation
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let live = presentation.live(in: model)
        HStack(spacing: 8) {
            if model.notices.current == nil {
                switch live {
                case .media:
                    // One view for both states, so pausing settles the bars rather than swapping in a mark.
                    PlayingIndicator(playing: model.media.snapshot.playing, tint: model.media.artworkTint)
                case .event:
                    if let event = model.liveEvent { EventCountdown(event: event) }
                case .files(let count):
                    Text(count, format: .number).monospacedDigit().fixedSize().foregroundStyle(.blue)
                        .contentTransition(.numericText(value: Double(count))).animation(reduceMotion ? nil : .smooth, value: count)
                case .call(let since):
                    // Not answered yet: no time runs, as on FaceTime's own call item.
                    if model.capture.callRinging { Text(tr("Calling…")).fixedSize().foregroundStyle(.secondary) }
                    else { Text(since, style: .timer).monospacedDigit().fixedSize().foregroundStyle(.green) }
                case .recording(let since):
                    Text(since, style: .timer).monospacedDigit().fixedSize().foregroundStyle(.red)
                case .capture(let since):
                    // How long, in the colour of the menu bar's indicator: orange with the microphone, green for the camera
                    // alone. The leading wing already says which app (or the camera).
                    Text(since, style: .timer).monospacedDigit().fixedSize()
                        .foregroundStyle(model.capture.state.microphone.isEmpty ? Color.green : Color.orange)
                case .transfer:
                    if let transfer = model.transfers.current {
                        // The level inside its ring, as a compact notice shows a battery; a quarter arc while the size is unknown.
                        Group {
                            if let fraction = transfer.fraction { LevelRing(percent: LevelRing.percent(fraction), size: 22) }
                            else { ProgressRing(fraction: nil, size: 22) }
                        }.foregroundStyle(.blue)
                    }
                case nil:
                    EmptyView()
                }
            } else if let notice = presentation.compactNotice(in: model) {
                NoticeTrailing(notice: notice, model: model)
            }
        }
        .fixedSize()
        // The wing follows what this side shows now ("0:04" is narrower than "1:02:03"), not its widest case.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            guard let kind = presentation.wingKind(in: model) else { return }
            let measure = PanelPresentation.WingMeasure(kind: kind, width: width.rounded(.up))
            if presentation.trailingMeasure != measure { presentation.trailingMeasure = measure }
        }
    }
}

/// The expanded island's content. Settings and Collapse live on the heading (context menu, accessibility actions), Escape and
/// a click outside; switching lives in the page dots, swipes, ← / → and the heading's menu.
struct IslandWorkspace: View {
    /// Top inset, page dots and bottom inset around the activity's own height.
    static let chrome: CGFloat = 4 + 18 + 10
    /// Concentric with the open island: its corner radius less the 24 pt side inset.
    static let innerRadius: CGFloat = NotchView.openRadius - 24
    let model: AppModel
    @Bindable var presentation: PanelPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let page = presentation.page(in: model)
        VStack(spacing: 0) {
            ZStack {
                ActivityContent(tab: page, model: model, presentation: presentation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(page)
                    .transition(reduceMotion ? .opacity : .push(from: presentation.tabForward ? .trailing : .leading))
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.32), value: page)
            if let error = model.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle.fill").lineLimit(1).help(error)
                    Spacer()
                    Button(tr("Dismiss")) { model.error = nil }.buttonStyle(.borderless)
                }
                .font(.caption).foregroundStyle(.orange).frame(height: 28)
            }
            PageDots(pages: presentation.pages(in: model), selection: page) { presentation.show($0, in: model) }.frame(height: 18)
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 10)
    }
}

/// Where this page sits among the others, and a click target for mouse users who cannot swipe. One page shows no dots.
private struct PageDots: View {
    let pages: [ActivityTab]
    let selection: ActivityTab
    let select: (ActivityTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 0) {
            if pages.count > 1 {
                ForEach(pages) { tab in PageDot(tab: tab, selected: tab == selection) { select(tab) } }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selection)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: pages)
    }
}

private struct PageDot: View {
    let tab: ActivityTab
    let selected: Bool
    let select: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: select) {
            Circle().fill(.white.opacity(selected ? 0.9 : (hovering ? 0.55 : 0.28))).frame(width: 6, height: 6)
                .scaleEffect(hovering && !selected ? 1.25 : 1)
                .frame(width: 14, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Elapsed / duration of the track as a coloured line along the island's visible edge: down the leading side, round the bottom,
/// up the trailing side. Drawn on the edge and clipped by the island, so it follows the island's own corners.
/// One Core Animation run to the end of the track: the render server moves the line, so the app wakes only when the track
/// changes, pauses or seeks (a 1 s TimelineView re-rendered the island every second).
/// The track's position as a line along an edge, in the artwork's colour: the island's sides and bottom, or the detached
/// bubble's circle. Core Animation runs it, so a playing track costs no SwiftUI updates.
struct TrackProgressOutline: NSViewRepresentable {
    enum Outline: Equatable {
        case island(radius: CGFloat)
        /// Inside the bubble's black rim, clockwise from the top.
        case circle(lineWidth: CGFloat)
    }
    let media: MediaData
    let tint: Color
    let outline: Outline
    func makeNSView(context: Context) -> ProgressEdge { ProgressEdge() }
    func updateNSView(_ view: ProgressEdge, context: Context) {
        view.update(media: media, color: NSColor(tint).withAlphaComponent(media.playing ? 0.95 : 0.5).cgColor, outline: outline)
    }
}

final class ProgressEdge: NSView {
    private let line = CAShapeLayer()
    private var shown: (media: MediaData, outline: TrackProgressOutline.Outline)?
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        line.fillColor = nil
        line.lineCap = .round
        layer?.addSublayer(line)
        setAccessibilityElement(false) // the scrubber carries the position for assistive technologies
        // Core Animation's clock stops while the Mac sleeps; the track does not. Re-anchor to the wall clock on wake.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(resync), name: name, object: nil)
        }
    }
    required init?(coder: NSCoder) { nil }
    deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }
    @objc private func resync() { if let shown { draw(shown.media, outline: shown.outline) } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); resync() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        if let shown { draw(shown.media, outline: shown.outline) }
    }
    func update(media: MediaData, color: CGColor, outline: TrackProgressOutline.Outline) {
        line.strokeColor = color
        if let shown, shown.media == media, shown.outline == outline { return }
        shown = (media, outline)
        draw(media, outline: outline)
    }
    private func draw(_ media: MediaData, outline: TrackProgressOutline.Outline) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        line.frame = bounds
        // Shape coordinates are SwiftUI's (top-left origin); the layer is not flipped.
        var flip = CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -bounds.height)
        switch outline {
        case .island(let radius):
            line.lineWidth = 4
            line.path = IslandEdge(radius: radius).path(in: bounds).cgPath.copy(using: &flip)
        case .circle(let lineWidth):
            line.lineWidth = lineWidth
            let circle = Path { path in
                path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: max(0, min(bounds.width, bounds.height) / 2 - 2),
                            startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
            }
            line.path = circle.cgPath.copy(using: &flip)
        }
        line.removeAnimation(forKey: "progress")
        let start = media.duration > 0 ? min(1, max(0, media.position(at: Date()) / media.duration)) : 0
        line.strokeEnd = start
        CATransaction.commit()
        guard media.playing, media.duration > 0, start < 1 else { return }
        let run = CABasicAnimation(keyPath: "strokeEnd")
        run.fromValue = start
        run.toValue = 1
        run.duration = media.duration * (1 - start) / media.rate
        run.fillMode = .forwards
        run.isRemovedOnCompletion = false
        line.add(run, forKey: "progress")
    }
}

private struct IslandEdge: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - r))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX + r, y: rect.maxY), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY - r), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
