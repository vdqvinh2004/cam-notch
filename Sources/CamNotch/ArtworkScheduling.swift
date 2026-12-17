import Foundation

/// Decodes the latest artwork off the main thread, one decode at a time. A burst of track changes lets the decode in
/// flight finish (an image decode cannot be cancelled) and then decodes only the newest artwork; results for artwork
/// that is no longer wanted are dropped.
@MainActor
final class ArtworkScheduler<Output: Sendable> {
    /// Receives each decoded result, or nil when the artwork is cleared.
    var deliver: ((Output?) -> Void)?
    private let decode: @Sendable (Data) async -> Output?
    /// The artwork the last delivered result belongs to; nil when cleared.
    private var shown: Data?
    /// The artwork the display should end up with.
    private var wanted: Data?
    private var pending: Data?
    private(set) var running = false

    init(decode: @escaping @Sendable (Data) async -> Output?) { self.decode = decode }

    /// Asks for this artwork; nil clears the display at once.
    func show(_ data: Data?) {
        guard data != wanted else {
            // A reconnect can resend identical bytes in a new snapshot buffer. Share that buffer.
            if shown == wanted { shown = data }
            wanted = data
            return
        }
        wanted = data
        pending = nil
        guard let data else { shown = nil; deliver?(nil); return }
        if data == shown { return }
        if running { pending = data } else { start(data) }
    }

    /// For a stopped or restarted stream: forgets queued work and ignores the decode in flight. A display still waiting
    /// for newer artwork is cleared rather than left on the previous track's; the stream's next update decodes again.
    func cancel() {
        pending = nil
        if wanted != shown { shown = nil; deliver?(nil) }
        wanted = shown
    }

    private func start(_ data: Data) {
        running = true
        let decode = decode
        Task { [weak self] in
            let output = await Task.detached(priority: .userInitiated) { await decode(data) }.value
            self?.finish(data, output)
        }
    }

    private func finish(_ data: Data, _ output: Output?) {
        running = false
        if data == wanted {
            shown = wanted
            pending = nil // a re-request of this same artwork while it was decoding
            deliver?(output)
        } else if let next = pending {
            pending = nil
            start(next)
        }
    }
}
