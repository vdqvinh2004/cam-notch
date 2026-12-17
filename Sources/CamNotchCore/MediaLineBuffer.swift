import Foundation

/// Frames the adapter's newline-delimited stream. Each incoming byte is scanned once, at most `limit` bytes of an
/// unfinished line are kept, and a longer line is skipped through its newline, even across reads; the next line is
/// read normally. Lines are handed out one at a time so a caller that resets mid-read stops at once.
public struct MediaLineBuffer {
    /// Artwork lines are a few hundred kB; anything over this is not a payload worth keeping.
    public static let defaultLimit = 16 * 1_024 * 1_024

    public let limit: Int
    private var pending = Data()
    private var chunk = Data()
    private var offset = 0
    private var skipping = false

    public init(limit: Int = defaultLimit) {
        self.limit = limit
    }

    /// Queues a read; take its lines with `next()`.
    public mutating func append(_ data: Data) {
        // Normally drained already; otherwise keep the unscanned rest ahead of the new bytes.
        chunk = offset < chunk.endIndex ? chunk[offset...] + data : data
        offset = chunk.startIndex
    }

    /// The next complete line without its newline, or nil until more data arrives.
    public mutating func next() -> Data? {
        while offset < chunk.endIndex {
            guard let end = chunk[offset...].firstIndex(of: 0x0A) else {
                let rest = chunk[offset...]
                offset = chunk.endIndex
                if skipping { break }
                if pending.count + rest.count > limit {
                    pending = Data()
                    skipping = true
                } else {
                    pending.append(rest)
                }
                break
            }
            let piece = chunk[offset..<end]
            offset = end + 1
            if skipping { skipping = false; continue }
            if pending.count + piece.count > limit { pending = Data(); continue }
            if pending.isEmpty { return Data(piece) }
            pending.append(piece)
            defer { pending = Data() }
            return pending
        }
        chunk = Data()
        offset = 0
        return nil
    }

    /// Forgets any unfinished or skipped line, for a new stream.
    public mutating func reset() {
        self = MediaLineBuffer(limit: limit)
    }
}
