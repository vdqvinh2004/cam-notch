/// When one display's controller looks for a full-screen window. Only while Hide in full-screen apps is on: turning it on
/// checks at once (the current Space may already be full screen), turning it off clears the answer. A Space or app switch
/// checks at once and again `delay` after the last switch, once its animation has ended; a burst of switches shares that
/// one follow-up. After `stop()` nothing runs, not even a follow-up already waiting.
@MainActor
public final class FullScreenScheduling {
    public typealias Sleep = @MainActor (Duration) async throws -> Void
    private let delay: Duration
    private let sleep: Sleep
    private let check: @MainActor () -> Void
    private let clear: @MainActor () -> Void
    private var followUp: Task<Void, Never>?
    private var enabled = false
    private var stopped = false

    // The default sleep is built here, not as a default argument: a closure default argument is emitted in the caller and
    // aborted at run time ("freed pointer was not the last allocation") when this module and the caller differ in -O.
    public init(delay: Duration = .milliseconds(800), sleep: Sleep? = nil,
                check: @escaping @MainActor () -> Void, clear: @escaping @MainActor () -> Void) {
        self.delay = delay
        self.sleep = sleep ?? { try await Task.sleep(for: $0) }
        self.check = check
        self.clear = clear
    }

    /// The preference as read now; cheap to repeat, only a change acts.
    public func setEnabled(_ on: Bool) {
        guard !stopped, on != enabled else { return }
        enabled = on
        if on { check() } else { cancelFollowUp(); clear() }
    }

    /// A Space or app switch.
    public func switched() {
        guard !stopped, enabled else { return }
        check()
        cancelFollowUp()
        followUp = Task { [weak self, delay, sleep] in
            do { try await sleep(delay) } catch { return }
            // Cancel and this run share the main actor, so a cancel that came before this point is always seen here.
            guard let self, !Task.isCancelled, !stopped, enabled else { return }
            followUp = nil
            check()
        }
    }

    public func stop() {
        stopped = true
        cancelFollowUp()
    }

    private func cancelFollowUp() {
        followUp?.cancel()
        followUp = nil
    }
}
