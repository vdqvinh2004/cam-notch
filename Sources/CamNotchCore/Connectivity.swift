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
    /// Apple's product ID from the device's Bluetooth Device ID record; nil for other makers or before it is read.
    public let appleProductID: Int?

    public init(id: String, name: String, battery: PeripheralBattery = PeripheralBattery(),
                appearance: PeripheralAppearance = .generic, appleProductID: Int? = nil) {
        self.id = id
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "Bluetooth device" : String(trimmed.prefix(120))
        self.battery = battery
        self.appearance = appearance
        self.appleProductID = appleProductID
    }

    public var symbol: String {
        if let modelSymbol { return modelSymbol }
        switch appearance {
        case .headphones: return "headphones"
        case .keyboard: return "keyboard"
        case .pointer: return "computermouse"
        case .generic: return "antenna.radiowaves.left.and.right"
        }
    }
}

extension ConnectedPeripheral {
    /// The symbol of this Apple or Beats model, told by its Apple product ID rather than its (renamable) name.
    public var modelSymbol: String? { appleProductID.flatMap { Self.appleModelSymbols[$0] } }

    /// Whether this device is behind a Core Audio output: a Bluetooth output's UID starts with the device address.
    public func carries(outputUID uid: String) -> Bool { uid.lowercased().hasPrefix(id.lowercased()) }

    // shortcut: Apple publishes no product ID list; these IDs are the ones AirPods and Beats report (0x2013 and 0x2024
    // checked on a Mac) and the Linux HID drivers list for Magic Mouse and Trackpad over Bluetooth. A model missing here
    // (the first Magic Mouse and Trackpad report a USB vendor ID) shows its Bluetooth class symbol; add new models as they ship.
    static let appleModelSymbols: [Int: String] = {
        // airpods.gen4 arrived in macOS 15.2; earlier systems draw the closest earlier model.
        let gen4 = if #available(macOS 15.2, *) { "airpods.gen4" } else { "airpods.gen3" }
        return [
            0x2002: "airpods", 0x200F: "airpods", 0x2013: "airpods.gen3", 0x2019: gen4, 0x201B: gen4,
            0x200E: "airpodspro", 0x2014: "airpodspro", 0x2024: "airpodspro",
            0x200A: "airpodsmax", 0x201F: "airpodsmax",
            0x2003: "beats.powerbeats3", 0x200B: "beats.powerbeats.pro", 0x2012: "beats.fitpro",
            0x2011: "beats.studiobuds", 0x2016: "beats.studiobuds.plus", 0x2005: "beats.earphones", 0x2010: "beats.earphones",
            0x2006: "beats.headphones", 0x2009: "beats.headphones", 0x200C: "beats.headphones", 0x2017: "beats.headphones",
            0x0269: "magicmouse", 0x0323: "magicmouse",
            0x0265: "rectangle.and.hand.point.up.left", 0x0324: "rectangle.and.hand.point.up.left",
        ]
    }()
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
