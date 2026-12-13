import Foundation
import CoreFoundation

public struct FocusSnapshot: Equatable, Sendable {
    public let active: Bool
    public let identifier: String?
    public let name: String?

    /// Private on-disk schema, accepted only when its required structure is unambiguous.
    public static func decode(assertions: Data, configurations: Data? = nil) -> Self? {
        guard assertions.count <= 524_288,
              let root = try? JSONSerialization.jsonObject(with: assertions) as? [String: Any],
              let stores = root["data"] as? [[String: Any]], stores.count == 1,
              let records = stores[0]["storeAssertionRecords"] as? [[String: Any]], records.count <= 32 else { return nil }
        if records.isEmpty { return Self(active: false, identifier: nil, name: nil) }
        var active: [(id: String, date: Double)] = []
        for record in records {
            guard let details = record["assertionDetails"] as? [String: Any],
                  let id = details["assertionDetailsModeIdentifier"] as? String,
                  !id.isEmpty, id.utf8.count <= 512,
                  let timestamp = record["assertionStartDateTimestamp"] as? NSNumber,
                  CFGetTypeID(timestamp) != CFBooleanGetTypeID(), timestamp.doubleValue.isFinite else { return nil }
            active.append((id, timestamp.doubleValue))
        }
        guard let latest = active.max(by: { $0.date < $1.date }),
              Set(active.filter { $0.date == latest.date }.map(\.id)).count == 1 else { return nil }
        var name: String?
        if let configurations, configurations.count <= 524_288,
           let root = try? JSONSerialization.jsonObject(with: configurations) as? [String: Any],
           let stores = root["data"] as? [[String: Any]], stores.count == 1,
           let modes = stores[0]["modeConfigurations"] as? [[String: Any]], modes.count <= 64 {
            let matches = modes.compactMap { $0["mode"] as? [String: Any] }.filter { $0["modeIdentifier"] as? String == latest.id }
            if matches.count == 1, let label = matches[0]["name"] as? String,
               !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, label.count <= 120 { name = label }
        }
        return Self(active: true, identifier: latest.id, name: name)
    }
}
