import AppKit
import SwiftUI
import Observation
import CamNotchCore

enum MediaStatus: Equatable { case loading, ready, empty, unavailable }

/// System Now Playing through the bundled mediaremote-adapter (ThirdParty/mediaremote-adapter). Since macOS 15.4 only
/// entitled processes may use MediaRemote; `/usr/bin/perl` is one, and loads the adapter framework that streams updates
/// as JSON lines. Commands run as short separate invocations.
@MainActor @Observable
final class MediaProvider {
    struct Adapter: Sendable {
        let script: URL
        let framework: URL

        /// The copies inside the app bundle; nil when run outside one (tests, `swift run`).
        static func bundled(_ bundle: Bundle = .main) -> Adapter? {
            guard let script = bundle.url(forResource: "mediaremote-adapter", withExtension: "pl"),
                  let framework = bundle.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
                  FileManager.default.fileExists(atPath: framework.appendingPathComponent("MediaRemoteAdapter").path) else { return nil }
            return Adapter(script: script, framework: framework)
        }
    }

    private(set) var snapshot = MediaData.empty
    /// `snapshot.artwork` decoded off the main thread to a 256-px thumbnail; nil until ready or when it is not an image.
    private(set) var artworkImage: NSImage?
    /// The artwork's most vivid colour, brightened for the dark island; nil without artwork.
    private(set) var artworkTint: Color?
    /// When playback last stopped; nil while playing.
    private(set) var pausedSince: Date?
    private(set) var status: MediaStatus = .loading
    /// The playing app, for its name and icon; nil when it cannot be found.
    private(set) var sourceApp: URL?
    var error: String?
    @ObservationIgnored var changed: ((MediaData, MediaData) -> Void)?
    @ObservationIgnored private let adapter: Adapter?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stream = MediaAdapterStream()
    @ObservationIgnored private var lines = MediaLineBuffer()
    @ObservationIgnored private var restart: Task<Void, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var clearing: Task<Void, Never>?
    @ObservationIgnored private var running = false
    /// `snapshot.artwork` to a 256-px thumbnail off the main thread, at most one decode running and one waiting.
    @ObservationIgnored private let artwork = ArtworkScheduler<ArtworkThumbnail> { ArtworkThumbnail($0) }

    init(adapter: Adapter? = .bundled()) {
        self.adapter = adapter
        artwork.deliver = { [weak self] image in
            self?.artworkImage = image.map { NSImage(cgImage: $0.image, size: NSSize(width: $0.image.width, height: $0.image.height)) }
            self?.artworkTint = image?.tint.map { Color(cgColor: $0) }
        }
    }

    func start() {
        running = true
        launch()
    }

    func stop() {
        running = false
        restart?.cancel(); restart = nil
        clearing?.cancel(); clearing = nil
        process?.terminate(); process = nil
        artwork.cancel()
    }

    /// Starts the stream again, for the person's Refresh.
    func refresh() {
        stop()
        failures = 0
        start()
    }

    private func launch() {
        guard running, process == nil else { return }
        guard let adapter else { status = .unavailable; return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [adapter.script.path, adapter.framework.path, "stream", "--micros", "--debounce=50"]
        // shortcut: if CamNotch is killed (not quit), the adapter lingers until its next write hits the closed pipe
        // (SIGPIPE); add a parent watchdog if that proves noisy. A normal quit terminates it in stop().
        process.environment = Self.environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let id = ObjectIdentifier(process)
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data, from: id) } }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(id) } }
        }
        stream = MediaAdapterStream()
        lines.reset()
        artwork.cancel()
        do {
            try process.run()
            self.process = process
        } catch {
            self.process = nil
            ended(id)
        }
    }

    private func receive(_ data: Data, from id: ObjectIdentifier) {
        guard let process, ObjectIdentifier(process) == id, !data.isEmpty else { return }
        lines.append(data)
        // A line over 16 MiB (artwork is a few hundred kB) is skipped through its newline; the next full payload recovers.
        while let line = lines.next() {
            if let value = stream.apply(line) { accept(value) }
        }
    }

    /// Players can report an empty item between two tracks. It becomes the state only if nothing follows within a moment,
    /// so a track change does not drop the player page and bring it back.
    func accept(_ value: MediaData) {
        clearing?.cancel(); clearing = nil
        guard value.title.isEmpty, status == .ready else { apply(value); return }
        clearing = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            self?.apply(value)
        }
    }

    func apply(_ value: MediaData) {
        failures = 0
        let previous = snapshot
        snapshot = value
        artwork.show(value.artwork)
        notePlayback()
        status = value.title.isEmpty ? .empty : .ready
        if previous.sourceBundleID != value.sourceBundleID {
            sourceApp = value.sourceBundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        }
        changed?(previous, value)
    }

    private func notePlayback() {
        if snapshot.playing { pausedSince = nil } else if pausedSince == nil { pausedSince = Date() }
    }

    /// The stream ends when perl or the adapter fails, or after sleep; restart with backoff. Three quick failures
    /// in a row mean MediaRemote is not reachable on this system.
    private func ended(_ id: ObjectIdentifier) {
        if let process, ObjectIdentifier(process) != id { return }
        process = nil
        guard running else { return }
        failures += 1
        if failures >= 3 { status = .unavailable; snapshot = .empty; sourceApp = nil; artwork.show(nil) }
        let delay = min(60.0, pow(2, Double(failures)))
        restart = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.launch()
        }
    }

    // MARK: Commands

    func send(_ command: MediaCommand) {
        guard status == .ready, snapshot.supports(command) else { return }
        if command == .togglePlayPause {
            // Answer at once; the stream confirms within a moment.
            let now = Date()
            snapshot.elapsed = snapshot.position(at: now)
            snapshot.sampledAt = now
            snapshot.playing.toggle()
            // With `playing` off and no pause time the track would stop being live until the stream confirms, and the
            // expanded island would jump to another page and back.
            notePlayback()
        }
        run(["send", "\(command.rawValue)"])
    }

    func seek(to seconds: Double) {
        guard status == .ready, snapshot.duration > 0, snapshot.supports(.seek) else { return }
        let target = min(max(0, seconds), snapshot.duration)
        let now = Date()
        snapshot.elapsed = target
        snapshot.sampledAt = now
        stream.seeked(to: target, at: now)
        run(["seek", "\(Int64(target * 1_000_000))"])
    }

    func openSource() {
        guard let sourceApp else { return }
        NSWorkspace.shared.openApplication(at: sourceApp, configuration: NSWorkspace.OpenConfiguration())
    }

    private func run(_ arguments: [String]) {
        guard let adapter else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [adapter.script.path, adapter.framework.path] + arguments
        process.environment = Self.environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            let failed = finished.terminationStatus != 0
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if failed { self?.error = tr("The player did not accept this command.") }
            } }
        }
        do {
            try process.run()
            error = nil
            // A command that hangs (player not responding) is stopped rather than left running.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if process.isRunning { process.terminate() } }
        } catch {
            self.error = tr("The player did not accept this command.")
        }
    }

    /// Only the system path: perl must not load modules or options from the person's environment (PERL5LIB, PERL5OPT).
    private static let environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
}

/// A bounded thumbnail of player artwork; decoding a large image never runs on the main thread.
struct ArtworkThumbnail: @unchecked Sendable { // CGImage is immutable.
    let image: CGImage

    init?(_ data: Data) {
        guard data.count <= 5 * 1_024 * 1_024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 256,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        self.image = image
        tint = Self.accentColor(image)
    }
    let tint: CGColor?

    /// The most vivid cell of an 8×8 downsample, lifted to full brightness so it reads on black; grey artwork gives white.
    /// An average would turn most covers grey.
    static func accentColor(_ image: CGImage) -> CGColor? {
        var pixels = [UInt8](repeating: 0, count: 8 * 8 * 4)
        guard let context = CGContext(data: &pixels, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        var best: (score: Double, rgb: [Double])?
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let rgb = (0..<3).map { Double(pixels[i + $0]) / 255 }
            let high = rgb.max()!, low = rgb.min()!
            guard high > 0.15 else { continue }
            let score = (high - low) / high * high // saturation weighted by brightness
            if score > (best?.score ?? 0) { best = (score, rgb) }
        }
        guard let rgb = best?.rgb, let high = rgb.max(), (high - rgb.min()!) / high > 0.25 else { return CGColor(gray: 1, alpha: 1) }
        return CGColor(srgbRed: rgb[0] / high, green: rgb[1] / high, blue: rgb[2] / high, alpha: 1)
    }
}

#if CAMNOTCH_QA
extension MediaProvider {
    /// QA builds only: the current track as paused, or no track at all, without the player's stream.
    func qaPause() { stop(); snapshot.playing = false; pausedSince = Date() }
    func qaClear() { stop(); status = .loading }
}
#endif
