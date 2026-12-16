import AppKit

/// Observes only lifecycle/lock broadcasts. Never locks, sleeps, unlocks or changes a Focus mode.
@MainActor
final class NoticeSessionMonitor {
    var changed: ((Bool) -> Void)?
    var lockChanged: ((Bool) -> Void)?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var inactiveReasons: Set<String> = []
    /// Locked now: read from the session when starting, then kept by the lock broadcasts.
    var locked: Bool { inactiveReasons.contains("lock") }

    func start() {
        guard workspaceObservers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let pairs: [(NSNotification.Name, String, Bool)] = [
            (NSWorkspace.willSleepNotification, "sleep", true), (NSWorkspace.didWakeNotification, "sleep", false),
            (NSWorkspace.screensDidSleepNotification, "screen", true), (NSWorkspace.screensDidWakeNotification, "screen", false),
            (NSWorkspace.sessionDidResignActiveNotification, "session", true), (NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
        ]
        for (name, reason, inactive) in pairs {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.update(reason, inactive: inactive) }
            })
        }
        for (name, inactive) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            distributedObservers.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name(name),
                object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.update("lock", inactive: inactive) }
            })
        }
        // Initial session check is local read-only metadata, never an authorization bypass.
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if session[kCGSessionOnConsoleKey as String] as? Bool != true { inactiveReasons.insert("session") }
            if session["CGSSessionScreenIsLocked"] as? Bool == true { inactiveReasons.insert("lock") }
        } else { inactiveReasons.insert("session") }
        changed?(!inactiveReasons.isEmpty)
    }

    private func update(_ reason: String, inactive: Bool) {
        if reason == "lock", inactiveReasons.contains(reason) != inactive { lockChanged?(inactive) }
        if inactive { inactiveReasons.insert(reason) } else { inactiveReasons.remove(reason) }
        changed?(!inactiveReasons.isEmpty)
    }

    func stop() {
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        for observer in distributedObservers { DistributedNotificationCenter.default().removeObserver(observer) }
        workspaceObservers.removeAll(); distributedObservers.removeAll(); inactiveReasons.removeAll()
        changed = nil; lockChanged = nil
    }
}
