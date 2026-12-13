import AppKit
import SwiftUI
import ImageIO
import CamNotchCore

struct AudioOutputNoticeView: View {
    let output: AudioOutputNotice
    var showName = true
    @State private var icon: NSImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: output.appearance.symbol).resizable().scaledToFit()
                        .padding(5)
                }
            }
            .frame(width: 48, height: 40)
            .accessibilityHidden(true)
            if showName { Text(output.name).font(.headline).lineLimit(1).truncationMode(.middle) }
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Audio output"))
        .accessibilityValue(Text(output.name))
        .task(id: output.iconURL) {
            icon = nil
            guard !Task.isCancelled, let url = output.iconURL else { return }
            icon = Self.loadIcon(url)
        }
    }

    static func loadIcon(_ url: URL) -> NSImage? {
        // Device-supplied icons stay local and bounded; unavailable/malformed files use a system symbol.
        guard url.isFileURL,
              let properties = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              properties.isRegularFile == true, let size = properties.fileSize, size <= 4 * 1024 * 1024,
              let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 4 * 1024 * 1024 + 1), data.count <= 4 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 128,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
