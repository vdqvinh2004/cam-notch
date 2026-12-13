import Foundation

public struct TrayItem: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let bookmark: Data

    public func resolve() throws -> URL { try resolution().url }

    fileprivate func resolution() throws -> (url: URL, stale: Bool) {
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard url.isFileURL else { throw TrayError.notFile }
        return (url, stale)
    }
}

public enum TrayError: Error, LocalizedError {
    case notFile, full, invalidStore
    public var errorDescription: String? {
        switch self {
        case .notFile: "Only local file references can be added."
        case .full: "The tray holds up to 128 references. Remove some before adding more."
        case .invalidStore: "The saved file tray could not be read. Its data has not been overwritten."
        }
    }
}

public struct TrayStore {
    public private(set) var items: [TrayItem] = []
    public let file: URL
    public init(file: URL) throws {
        self.file = file
        try load()
    }

    private mutating func load() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 8 * 1_024 * 1_024 + 1) ?? Data()
        guard data.count <= 8 * 1_024 * 1_024,
              let decoded = try? JSONDecoder().decode([TrayItem].self, from: data),
              decoded.count <= 128,
              Set(decoded.map(\.id)).count == decoded.count,
              decoded.allSatisfy({ $0.bookmark.count <= 64 * 1_024 }) else { throw TrayError.invalidStore }
        items = decoded
    }

    public mutating func add(_ urls: [URL]) throws {
        guard !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { throw TrayError.notFile }
        var next = items
        var known = Set(items.compactMap { try? $0.resolve().standardizedFileURL })
        for url in urls {
            let normalized = url.standardizedFileURL
            guard known.insert(normalized).inserted else { continue }
            guard next.count < 128 else { throw TrayError.full }
            // shortcut: unsandboxed local app; use security-scoped bookmarks if sandbox distribution is chosen.
            let bookmark = try normalized.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
            guard bookmark.count <= 64 * 1_024 else { throw TrayError.invalidStore }
            next.append(TrayItem(id: UUID(), name: normalized.lastPathComponent, bookmark: bookmark))
        }
        try commit(next)
    }

    /// Refresh only the stored reference; never alter the original file.
    public mutating func refresh(id: UUID) throws -> URL {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        let item = items[index]
        let result = try item.resolution()
        guard FileManager.default.fileExists(atPath: result.url.path) else { throw CocoaError(.fileNoSuchFile) }
        if result.stale || item.name != result.url.lastPathComponent {
            let bookmark = try result.url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
            guard bookmark.count <= 64 * 1_024 else { throw TrayError.invalidStore }
            var next = items
            next[index] = TrayItem(id: item.id, name: result.url.lastPathComponent, bookmark: bookmark)
            try commit(next)
        }
        return result.url
    }

    public mutating func remove(id: UUID) throws { try commit(items.filter { $0.id != id }) }
    public mutating func clear() throws { try commit([]) }

    private mutating func commit(_ next: [TrayItem]) throws {
        let data = try JSONEncoder().encode(next)
        guard data.count <= 8 * 1_024 * 1_024 else { throw TrayError.invalidStore }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: [.atomic])
        items = next
    }
}
