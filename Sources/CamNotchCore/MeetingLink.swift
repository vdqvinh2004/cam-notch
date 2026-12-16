import Foundation

public enum MeetingLink {
    public static func validated(_ url: URL?) -> URL? {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        return url
    }

    /// Video-meeting services, for finding the link an invitation puts in its location or notes instead of its URL.
    static let hosts = ["meet.google.com", "zoom.us", "zoomgov.com", "teams.microsoft.com", "teams.live.com", "facetime.apple.com",
                        "webex.com", "whereby.com", "meet.jit.si", "chime.aws", "gotomeeting.com", "bluejeans.com", "meet.lync.com"]

    /// The first meeting link in these texts (URL, location, notes), found by the system's link detector.
    public static func detect(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) where text.utf16.count <= 20_000 {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = validated(match.url), let host = url.host?.lowercased(),
                      hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { continue }
                return url
            }
        }
        return nil
    }
}
