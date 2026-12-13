import Foundation

public enum CalendarVisibility {
    public static func decode(_ data: Data?) -> Set<String>? {
        guard let data else { return [] }
        guard data.count <= 1_048_576,
              let values = try? JSONDecoder().decode([String].self, from: data),
              values.count <= 1_024,
              values.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 1_024 }),
              Set(values).count == values.count else { return nil }
        return Set(values)
    }

    public static func encode(_ included: Set<String>) -> Data? {
        guard included.count <= 1_024,
              included.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 1_024 }),
              let data = try? JSONEncoder().encode(included.sorted()), data.count <= 1_048_576 else { return nil }
        return data
    }
}
