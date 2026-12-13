import SwiftUI
import CamNotchCore

struct StatusNoticeView: View {
    let notice: Notice
    var artwork: NSImage? = nil
    var body: some View {
        HStack(spacing: 10) {
            if notice.kind == .media, artwork != nil {
                MediaArtwork(image: artwork, size: 40).equatable().accessibilityHidden(true)
            } else {
                Image(systemName: symbol).font(.title2).frame(width: 30).accessibilityHidden(true)
                    .foregroundStyle(notice.kind == .peripheralBattery ? Color.orange : Color.primary)
            }
            VStack(spacing: 2) {
                Text(notice.title).font(.headline).lineLimit(1).truncationMode(.middle)
                if !notice.message.isEmpty {
                    Text(notice.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 500).padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
        .accessibilityElement(children: .combine)
    }
    private var symbol: String {
        switch notice.kind {
        case .power: "powerplug.fill"
        case .lowPower, .battery: "battery.25percent"
        case .peripheralBattery: "headphones"
        case .calendar: "calendar"
        case .hourly: "clock"
        case .media: "music.note"
        case .focus: "moon.fill"
        case .connectivity: "antenna.radiowaves.left.and.right"
        default: "bell"
        }
    }
}
