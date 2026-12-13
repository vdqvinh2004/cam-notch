import SwiftUI
import CamNotchCore

struct NoticeView: View {
    let notice: Notice
    var options = NoticePreferences()
    var artwork: NSImage? = nil

    var body: some View {
        Group {
            if let connection = notice.connection {
                ConnectivityNoticeView(change: connection).id(notice.id)
            } else if let output = notice.audioOutput {
                AudioOutputNoticeView(output: output, showName: options.showOutputName).id(notice.id)
            } else if let level = notice.level {
                LevelNoticeView(level: level, options: options).id(level.kind)
            } else {
                StatusNoticeView(notice: notice, artwork: artwork)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64)
    }
}

private struct LevelNoticeView: View {
    let level: NoticeLevel
    let options: NoticePreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedValue: Double
    @State private var firstAppearance = true

    init(level: NoticeLevel, options: NoticePreferences) {
        self.level = level
        self.options = options
        _displayedValue = State(initialValue: level.initialValue)
    }

    var body: some View {
        VStack(spacing: 4) {
            if level.kind == .battery {
                Text(tr("Low battery")).font(.caption).foregroundStyle(.orange)
            }
            HStack(spacing: 12) {
            if options.showHUDSymbol {
                Image(systemName: symbol).font(.body).frame(width: 20).accessibilityHidden(true)
            }
            GeometryReader { geometry in
                Capsule()
                    .fill(.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(options.style == .accent || options.style == .glow ? Color.accentColor : Color.white)
                            .frame(width: geometry.size.width * (reduceMotion ? level.displayValue : displayedValue))
                            .shadow(color: options.style == .glow ? Color.accentColor.opacity(0.65) : .clear, radius: 4, y: 1)
                    }
            }
            .frame(height: 8)
            if options.showPercentage {
            numericLabel.font(.caption).monospacedDigit().fixedSize()
            }
            }
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(levelLabel)
        .accessibilityValue(level.muted ? Text(tr("Muted")) : Text(level.value, format: .percent.precision(.fractionLength(0))))
        .task(id: level) {
            let entrance = firstAppearance
            firstAppearance = false
            if entrance && !reduceMotion && options.speed != .instant && displayedValue != level.displayValue {
                // Start once the opening notch has begun revealing the bar, rather than waiting for full expansion.
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion || options.speed == .instant ? nil : .easeOut(duration: options.speed == .fast ? 0.12 : 0.22)) {
                displayedValue = level.displayValue
            }
        }
    }

    @ViewBuilder private var numericLabel: some View {
        if options.style == .decibel && level.kind == .volume {
            if level.muted { Text(tr("Muted")) }
            else if let decibels = level.decibels {
                HStack(spacing: 2) { Text(decibels, format: .number.precision(.fractionLength(1))); Text(tr("dB")) }
            } else { Text(tr("dB —")) }
        } else {
            ZStack(alignment: .trailing) {
                Text(1.0, format: .percent.precision(.fractionLength(0))).hidden()
                Text(level.displayValue, format: .percent.precision(.fractionLength(0)))
            }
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
        if level.kind == .battery { return "battery.25percent" }
        if level.kind == .brightness { return "sun.max.fill" }
        if level.muted { return "speaker.slash.fill" }
        return level.value == 0 ? "speaker.fill" : "speaker.wave.2.fill"
    }
}
