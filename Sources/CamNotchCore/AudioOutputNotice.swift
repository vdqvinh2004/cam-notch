import Foundation

public enum AudioOutputAppearance: Sendable {
    case mac, headphones, speaker, generic

    public var symbol: String {
        switch self {
        case .mac: "laptopcomputer"
        case .headphones: "headphones"
        case .speaker: "hifispeaker.fill"
        case .generic: "speaker.wave.2.fill"
        }
    }
}

public struct AudioOutputNotice: Equatable, Sendable {
    public let name: String
    public let appearance: AudioOutputAppearance
    public let iconURL: URL?
    /// The device's Core Audio UID: names can repeat, this cannot.
    public let uid: String?

    public init(name: String, appearance: AudioOutputAppearance = .generic, iconURL: URL? = nil, uid: String? = nil) {
        self.name = name
        self.uid = uid
        self.appearance = appearance
        self.iconURL = iconURL?.isFileURL == true ? iconURL : nil
    }

    /// Whether this output is that Bluetooth device: by the address its UID starts with, else (no UID) by name.
    public func belongs(to device: ConnectedPeripheral) -> Bool {
        uid.map(device.carries(outputUID:)) ?? (name == device.name)
    }
}
