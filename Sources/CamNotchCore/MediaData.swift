import Foundation
import CoreFoundation

public struct MediaIdentity: Equatable, Sendable {
    public let sourcePID: Int?
    public let title: String
    public let artist: String
    public let album: String

    public init(sourcePID: Int?, title: String, artist: String, album: String) {
        self.sourcePID = sourcePID.flatMap { $0 > 0 ? $0 : nil }
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        self.album = album.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// MediaRemote command ids the adapter's `send` accepts (MRCommand).
public enum MediaCommand: Int, Sendable {
    case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5, seek = 24
}

/// The system Now Playing state, from one mediaremote-adapter payload. Values out of range or of the wrong type are
/// treated as missing, never coerced.
public struct MediaData: Equatable, Sendable {
    public var identity: MediaIdentity
    /// The app that plays (the parent app for helpers such as a browser's web content process).
    public var sourceBundleID: String?
    public var duration: Double
    public var elapsed: Double
    public var playing: Bool
    /// Seconds of track per second while playing: 1, or the player's speed (a podcast at 1.5×).
    public var rate: Double
    public var artwork: Data?
    /// When `elapsed` was true.
    public var sampledAt: Date
    /// Enabled command ids; nil when the player does not list them.
    public var commands: Set<Int>?

    public static let empty = MediaData(adapter: [:])

    public init(adapter raw: [String: Any], at now: Date = Date()) {
        identity = MediaIdentity(sourcePID: MediaValue.integer(raw["processIdentifier"]),
                                 title: MediaValue.text(raw["title"]) ?? "",
                                 artist: MediaValue.text(raw["artist"]) ?? "",
                                 album: MediaValue.text(raw["album"]) ?? "")
        sourceBundleID = MediaValue.text(raw["parentApplicationBundleIdentifier"]) ?? MediaValue.text(raw["bundleIdentifier"])
        let week = 604_800_000_000.0
        duration = (MediaValue.number(raw["durationMicros"], range: 0...week) ?? 0) / 1_000_000
        elapsed = (MediaValue.number(raw["elapsedTimeMicros"], range: 0...week) ?? 0) / 1_000_000
        let playbackRate = MediaValue.number(raw["playbackRate"], range: 0...16) ?? 0
        playing = MediaValue.bool(raw["playing"]) ?? (playbackRate > 0)
        rate = playbackRate > 0 ? playbackRate : 1 // paused reports 0; the speed matters only while playing
        artwork = MediaValue.artwork(raw["artworkData"])
        // A timestamp from the future (clock skew) would freeze progress; one from far in the past is fine.
        let stamp = MediaValue.number(raw["timestampEpochMicros"], range: 0...4_102_444_800_000_000).map { Date(timeIntervalSince1970: $0 / 1_000_000) }
        sampledAt = stamp.map { min($0, now) } ?? now
        commands = (raw["supportedCommands"] as? [[String: Any]]).map { list in
            Set(list.prefix(64).compactMap { entry in
                MediaValue.bool(entry["enabled"]) == false ? nil : MediaValue.integer(entry["id"])
            })
        }
    }

    public var title: String { identity.title }
    public var artist: String { identity.artist }
    public var album: String { identity.album }

    /// Whether the player accepts `command`; unknown lists allow it (the adapter validates again).
    public func supports(_ command: MediaCommand) -> Bool { commands?.contains(command.rawValue) ?? true }

    public func position(at date: Date) -> Double {
        let value = elapsed + (playing ? rate * max(0, date.timeIntervalSince(sampledAt)) : 0)
        return duration > 0 ? min(duration, value) : value
    }
}

/// Folds the adapter's `stream` output (one JSON object per line) into the current state: a full payload replaces it,
/// a diff updates it, and a null value removes a key. Keep artwork decoded in `last`, not as base64 in `state`.
public struct MediaAdapterStream {
    private var state: [String: Any] = [:]
    private var last: MediaData?
    public init() {}

    /// The new state, or nil when the line is not a valid data update (it is then ignored).
    public mutating func apply(_ line: Data, at now: Date = Date()) -> MediaData? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data", var payload = object["payload"] as? [String: Any] else { return nil }
        let before = state
        let diff = MediaValue.bool(object["diff"]) == true
        let sent = payload.removeValue(forKey: "artworkData")
        // Only a diff without the key inherits artwork. Null or invalid replacements clear it.
        var artwork = last?.artwork
        if !diff || sent != nil {
            let decoded = MediaValue.artwork(sent)
            if decoded != artwork { artwork = decoded }
        }
        if diff {
            for (key, value) in payload {
                if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
            }
        } else {
            state = payload
        }
        var data = MediaData(adapter: state, at: now)
        // Players often flip play/pause without a fresh position: the old sample would put a paused track back where it
        // was last sampled, and a resumed one ahead by the pause. Anchor the position where the track was at the flip.
        if let last, data.playing != last.playing, data.identity == last.identity,
           ["elapsedTimeMicros", "timestampEpochMicros"].allSatisfy({ (before[$0] as? NSNumber) == (state[$0] as? NSNumber) }) {
            let position = last.position(at: now)
            state["elapsedTimeMicros"] = NSNumber(value: (position * 1_000_000).rounded(.down))
            state["timestampEpochMicros"] = NSNumber(value: (now.timeIntervalSince1970 * 1_000_000).rounded(.down))
            data = MediaData(adapter: state, at: now)
        }
        data.artwork = artwork
        last = data
        return data
    }

    /// A seek the app sent: later lines that carry no fresh position continue from there, not from before the seek.
    public mutating func seeked(to seconds: Double, at now: Date = Date()) {
        guard let previous = last else { return }
        state["elapsedTimeMicros"] = NSNumber(value: (seconds * 1_000_000).rounded(.down))
        state["timestampEpochMicros"] = NSNumber(value: (now.timeIntervalSince1970 * 1_000_000).rounded(.down))
        last = MediaData(adapter: state, at: now)
        last?.artwork = previous.artwork
    }
}

private enum MediaValue {
    static func text(_ raw: Any?) -> String? {
        guard let text = raw as? String, text.utf8.count <= 16_384, text.count <= 4_096 else { return nil }
        return text
    }
    static func number(_ raw: Any?, range: ClosedRange<Double>) -> Double? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite && range.contains(value) ? value : nil
    }
    static func integer(_ raw: Any?) -> Int? {
        guard let value = number(raw, range: Double(Int32.min)...Double(Int32.max)), value.rounded(.towardZero) == value else { return nil }
        return Int(value)
    }
    static func artwork(_ raw: Any?) -> Data? {
        guard let text = raw as? String, text.utf8.count <= 7 * 1_024 * 1_024,
              let data = Data(base64Encoded: text), data.count <= 5 * 1_024 * 1_024 else { return nil }
        return data
    }
    static func bool(_ raw: Any?) -> Bool? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }
}
