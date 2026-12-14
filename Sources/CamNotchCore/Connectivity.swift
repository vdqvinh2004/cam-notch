import Foundation

public struct PeripheralBattery: Equatable, Sendable {
    public let single: Int?
    public let left: Int?
    public let right: Int?
    public let caseLevel: Int?

    public init(values: [String: Int] = [:]) {
        // Private getters can use zero for missing data; never claim a dead battery from that value.
        func valid(_ key: String) -> Int? {
            guard let value = values[key], (1...100).contains(value) else { return nil }
            return value
        }
        single = valid("single")
        left = valid("left")
        right = valid("right")
        caseLevel = valid("case")
    }

    /// The one level a compact view shows: the emptier earbud, else the device, else the case.
    public var lowest: Int? {
        [left, right].compactMap { $0 }.min() ?? single ?? caseLevel
    }
}

public enum PeripheralAppearance: Sendable {
    case generic, headphones, keyboard, pointer

    public init(majorClass: UInt32, minorClass: UInt32) {
        // Bluetooth Assigned Numbers: audio major (4) with a headset, hands-free or headphones minor; peripheral major (5)
        // whose minor's top bits say keyboard (0x10), pointing device (0x20) or both (0x30, drawn as a keyboard).
        switch majorClass {
        case 4 where [1, 2, 6].contains(minorClass): self = .headphones
        case 5 where minorClass & 0x30 == 0x20: self = .pointer
        case 5 where minorClass & 0x10 != 0: self = .keyboard
        default: self = .generic
        }
    }
}

public struct ConnectedPeripheral: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let battery: PeripheralBattery
    public let appearance: PeripheralAppearance

    public init(id: String, name: String, battery: PeripheralBattery = PeripheralBattery(),
                appearance: PeripheralAppearance = .generic) {
        self.id = id
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "Bluetooth device" : String(trimmed.prefix(120))
        self.battery = battery
        self.appearance = appearance
    }

    /// shortcut: AirPods are told by their name (Bluetooth reports no model), so a renamed pair shows the headphones symbol.
    public var symbol: String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        switch appearance {
        case .headphones: return "headphones"
        case .keyboard: return "keyboard"
        case .pointer: return name.contains("trackpad") ? "rectangle.and.hand.point.up.left" : "computermouse"
        case .generic: return "antenna.radiowaves.left.and.right"
        }
    }
}

public struct ConnectivityChange: Equatable, Sendable {
    public let device: ConnectedPeripheral
    public let connected: Bool

    public init(device: ConnectedPeripheral, connected: Bool) {
        self.device = device
        self.connected = connected
    }
}

public struct ConnectivityChanges: Sendable {
    private var settled: [String: ConnectedPeripheral]?
    private var candidateIDs: Set<String>?
    private var candidateSince: Date?
    private var lastSample: Date?
    public init() {}

    public mutating func reset() { self = Self() }

    /// Seen connected but not yet announced: its notice comes once the change has held for a second.
    public func arriving(_ id: String) -> Bool { candidateIDs?.contains(id) == true && settled?[id] == nil }

    public mutating func observe(_ devices: [ConnectedPeripheral], at now: Date) -> [ConnectivityChange] {
        let snapshot = Dictionary(devices.prefix(64).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let baseline = lastSample.map { now < $0 || now.timeIntervalSince($0) > 10 } ?? true
        lastSample = now
        guard !baseline, let settled else {
            self.settled = snapshot
            candidateIDs = nil
            candidateSince = nil
            return []
        }
        let ids = Set(snapshot.keys)
        if ids == Set(settled.keys) {
            self.settled = snapshot
            candidateIDs = nil
            candidateSince = nil
            return []
        }
        guard candidateIDs == ids, let candidateSince else {
            candidateIDs = ids
            candidateSince = now
            return []
        }
        guard now.timeIntervalSince(candidateSince) >= 1 else { return [] }
        let removed = settled.keys.filter { snapshot[$0] == nil }.sorted().map {
            ConnectivityChange(device: settled[$0]!, connected: false)
        }
        let added = snapshot.keys.filter { settled[$0] == nil }.sorted().map {
            ConnectivityChange(device: snapshot[$0]!, connected: true)
        }
        self.settled = snapshot
        self.candidateIDs = nil
        self.candidateSince = nil
        return removed + added
    }
}
