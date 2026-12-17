import Foundation
import Observation
import CamNotchCore

/// Opt-in, read-only private local state; unavailable is never interpreted as Focus off.
@MainActor @Observable
final class FocusProvider {
    private(set) var requested = false
    private(set) var snapshot: FocusSnapshot?
    private(set) var status = tr("Focus observation is off.")
    @ObservationIgnored var changed: ((FocusSnapshot?, FocusSnapshot?) -> Void)?
    @ObservationIgnored private var watchers: [DispatchSourceFileSystemObject] = []
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var confirming: Task<Void, Never>?
    @ObservationIgnored private let directory: URL

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB")) {
        self.directory = directory
    }

    func start() {
        guard !requested else { return }
        requested = true
        refresh()
        watch()
    }

    /// Watches the folder (Focus replaces Assertions.json with a new file) and the file itself (in case it is rewritten in
    /// place). Every event re-attaches both, since a replaced file or folder leaves the old descriptor on a dead inode.
    /// Without the folder yet (Focus never used), it looks again every 30 s.
    private func watch() {
        unwatch()
        guard requested else { return }
        for url in [directory, directory.appendingPathComponent("Assertions.json")] {
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.refresh()
                    self?.watch()
                }
            }
            source.setCancelHandler { close(fd) }
            source.resume()
            watchers.append(source)
        }
        if watchers.isEmpty {
            retry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                self?.refresh()
                self?.watch()
            }
        }
    }

    private func unwatch() {
        watchers.forEach { $0.cancel() }; watchers = []
        retry?.cancel(); retry = nil
    }
    func refresh(confirmed: Bool = false) {
        confirming?.cancel(); confirming = nil
        let previous = snapshot
        let next = Self.boundedRead(directory.appendingPathComponent("Assertions.json")).flatMap {
            FocusSnapshot.decode(assertions: $0, configurations: Self.boundedRead(directory.appendingPathComponent("ModeConfigurations.json")))
        }
        // Focus renames a new file over Assertions.json, and a read in between can fail. A known state becomes unknown only
        // if it is still unreadable a moment later, so the media and calendar pages it gates do not blink.
        if next == nil, previous != nil, !confirmed {
            confirming = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                self?.refresh(confirmed: true)
            }
            return
        }
        snapshot = next
        if let snapshot {
            status = snapshot.active ? trf("Focus active: %@", snapshot.name ?? tr("Focus")) : tr("Focus off (local assertion state).")
        } else {
            status = tr("Focus unavailable: access denied or unsupported local schema. No permission is requested automatically; unknown is not Off.")
        }
        if previous != snapshot { changed?(previous, snapshot) }
    }
    private static func boundedRead(_ url: URL) -> Data? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let count = values.fileSize, count <= 524_288,
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 524_289), data.count <= 524_288 else { return nil }
        return data
    }
    func stop() {
        unwatch()
        confirming?.cancel(); confirming = nil
        requested = false; snapshot = nil
        status = tr("Focus observation is off.")
    }
}
