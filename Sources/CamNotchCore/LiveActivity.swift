import Foundation

/// Which apps the microphone indicator belongs to, and which of them mean a call.
/// macOS has no call API (CallKit's observer is unavailable on macOS): a call is a known calling app holding the microphone.
public enum CaptureApps {
    private static let callApps: Set<String> = [
        "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap",
        "com.hnc.Discord", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "ru.keepcoder.Telegram", "org.telegram.desktop",
        "com.skype.skype", "Cisco-Systems.Spark", "com.facebook.archon", "org.whispersystems.signal-desktop",
    ]
    /// Apple apps that record on the owner's request; other Apple processes (Siri, dictation) are system listeners.
    private static let appleRecorders: Set<String> = [
        "com.apple.FaceTime", "com.apple.VoiceMemos", "com.apple.QuickTimePlayerX", "com.apple.PhotoBooth",
        "com.apple.garageband10", "com.apple.logic10", "com.apple.iMovieApp", "com.apple.Notes", "com.apple.Safari",
        "com.apple.WebKit.GPU",
    ]

    /// Helper processes report their own bundle identifier; attribute them to the app that owns them.
    public static func owner(of bundleID: String) -> String {
        // FaceTime calls (and iPhone calls relayed through FaceTime) hold the microphone in this system daemon, never in
        // FaceTime itself (seen on macOS 27.0.1 during a FaceTime call).
        if bundleID == "com.apple.avconferenced" { return "com.apple.FaceTime" }
        guard let range = bundleID.range(of: ".helper", options: .caseInsensitive) else { return bundleID }
        return String(bundleID[..<range.lowerBound])
    }
    public static func isCall(_ owner: String) -> Bool { callApps.contains(owner) }
    public static func counts(_ owner: String) -> Bool {
        !owner.isEmpty && (!owner.hasPrefix("com.apple.") || appleRecorders.contains(owner))
    }
    /// Distinct owners in first-seen order, without system listeners.
    public static func owners(of bundleIDs: [String]) -> [String] {
        var seen = Set<String>()
        return bundleIDs.map(owner(of:)).filter { counts($0) && seen.insert($0).inserted }
    }
}

/// The call time FaceTime shows beside its menu bar item, such as "FaceTime Video 00:17" or "Audio 1:02:03": a label,
/// then minutes and seconds, with hours when the call is that long. A bare time is refused, since it may be a clock.
public enum CallClock {
    public static func elapsed(in text: String) -> TimeInterval? {
        let words = text.split(whereSeparator: \.isWhitespace) // FaceTime separates them with a no-break space
        guard words.count >= 2, let last = words.last else { return nil }
        let fields = last.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (2...3).contains(fields.count), last.split(separator: ":").last?.count == 2,
              let values = fields as? [Int], values.allSatisfy({ $0 >= 0 }), values.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return TimeInterval(values.reduce(0) { $0 * 60 + $1 })
    }
}

/// What kind of call FaceTime holds, from the call item published for the Touch Bar (seen on macOS 27): FaceTime's item
/// is a video call ("FaceTime Video 04:10"); Phone's item is a FaceTime audio call when it says so ("FaceTime Audio
/// 00:02") or is a bare button, else a call through the iPhone ("Using Your iPhone 00:11").
public enum CallKind: Equatable, Sendable {
    case video, audio, phone

    public init?(source: String, texts: [String]) {
        switch source {
        case "com.apple.FaceTime": self = .video
        case "com.apple.mobilephone": self = texts.isEmpty || texts.contains { $0.hasPrefix("FaceTime") } ? .audio : .phone
        default: return nil
        }
    }
}

/// How long a call or capture has run survives CamNotch restarting under it (an update, a crash): the start is kept
/// when the same holder was still running at the last heartbeat, at most `gap` ago. A call that ended and a new one that
/// began in that gap, while CamNotch was not running, would keep the old start.
public struct CaptureResume: Codable, Equatable, Sendable {
    public var key: String
    public var since: Date
    public var seen: Date
    public init(key: String, since: Date, seen: Date) { self.key = key; self.since = since; self.seen = seen }

    public static let gap: TimeInterval = 90
    /// How long a call may drop the microphone and still be the same call: switching the input to headphones stops it
    /// for a moment. A new call takes longer to place: one dialled 11 s after the last ended was seen taking over its time.
    public static let interruption: TimeInterval = 5
    /// The start for `key` seen at `now`: the saved one when it continues, otherwise `now`.
    public static func since(_ key: String, now: Date, saved: [CaptureResume], gap: TimeInterval = gap) -> Date {
        guard let record = saved.first(where: { $0.key == key }), record.since <= now,
              now.timeIntervalSince(record.seen) <= gap else { return now }
        return record.since
    }
}

public enum TransferName {
    /// Browsers download into a placeholder named after the final file.
    public static func display(_ fileName: String) -> String {
        for suffix in [".download", ".crdownload", ".part", ".partial"] where fileName.count > suffix.count && fileName.lowercased().hasSuffix(suffix) {
            return String(fileName.dropLast(suffix.count))
        }
        return fileName
    }
}
