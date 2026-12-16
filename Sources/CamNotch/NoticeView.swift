import SwiftUI
import CamNotchCore

struct NoticeView: View {
    let notice: Notice
    var artwork: NSImage? = nil

    var body: some View {
        Group {
            if let level = notice.level {
                LevelNoticeView(level: level).id(level.kind)
            } else {
                StatusNoticeView(notice: notice, artwork: artwork)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64)
    }
}

private struct LevelNoticeView: View {
    let level: NoticeLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedValue: Double
    @State private var firstAppearance = true

    init(level: NoticeLevel) {
        self.level = level
        _displayedValue = State(initialValue: level.initialValue)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.body).frame(width: 20).accessibilityHidden(true)
            GeometryReader { geometry in
                Capsule()
                    .fill(.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.white)
                            .frame(width: geometry.size.width * (reduceMotion ? level.displayValue : displayedValue))
                    }
            }
            .frame(height: 8)
            numericLabel.font(.caption).monospacedDigit().fixedSize()
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(levelLabel)
        .accessibilityValue(level.muted ? Text(tr("Muted")) : Text(level.value, format: .percent.precision(.fractionLength(0))))
        .task(id: level) {
            let entrance = firstAppearance
            firstAppearance = false
            if entrance && !reduceMotion && displayedValue != level.displayValue {
                // Start once the opening notch has begun revealing the bar, rather than waiting for full expansion.
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                displayedValue = level.displayValue
            }
        }
    }

    private var numericLabel: some View {
        ZStack(alignment: .trailing) {
            Text(1.0, format: .percent.precision(.fractionLength(0))).hidden()
            Text(level.displayValue, format: .percent.precision(.fractionLength(0)))
        }
    }

    private var levelLabel: Text {
        switch level.kind {
        case .volume: Text(tr("Volume"))
        case .brightness: Text(tr("Brightness"))
        case .battery: Text(tr("Low battery"))
        }
    }

    private var symbol: String {
        if level.kind == .brightness { return "sun.max.fill" }
        if level.muted { return "speaker.slash.fill" }
        return level.value == 0 ? "speaker.fill" : "speaker.wave.2.fill"
    }
}
