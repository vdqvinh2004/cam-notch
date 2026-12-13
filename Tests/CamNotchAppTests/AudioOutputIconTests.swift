import AppKit
import CoreAudio
import Testing
@testable import CamNotch

@Test @MainActor func outputAppearanceUsesTransportAndTerminalMetadata() {
    #expect(AudioProvider.appearance(transport: kAudioDeviceTransportTypeBuiltIn, terminals: []) == .mac)
    #expect(AudioProvider.appearance(transport: kAudioDeviceTransportTypeBuiltIn,
                                    terminals: [kAudioStreamTerminalTypeHeadphones]) == .headphones)
    #expect(AudioProvider.appearance(transport: kAudioDeviceTransportTypeBluetooth,
                                    terminals: [kAudioStreamTerminalTypeSpeaker]) == .speaker)
    #expect(AudioProvider.appearance(transport: kAudioDeviceTransportTypeBluetooth,
                                    terminals: [kAudioStreamTerminalTypeHeadphones]) == .headphones)
    #expect(AudioProvider.appearance(transport: nil, terminals: []) == .generic)
}

@Test @MainActor func audioOutputIconsDecodeLocallyWithBoundedFallback() throws {
    #expect(AudioOutputNoticeView.loadIcon(URL(string: "https://example.invalid/icon.png")!) == nil)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("icon.png")
    try Data("not an image".utf8).write(to: file)
    #expect(AudioOutputNoticeView.loadIcon(file) == nil)
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: file)
    #expect(AudioOutputNoticeView.loadIcon(file) != nil)
    try Data(repeating: 0, count: 4 * 1024 * 1024 + 1).write(to: file)
    #expect(AudioOutputNoticeView.loadIcon(file) == nil)
}
