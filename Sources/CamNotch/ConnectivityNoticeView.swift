import SwiftUI
import CamNotchCore

struct ConnectivityNoticeView: View {
    let change: ConnectivityChange
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    private var settled: Bool { reduceMotion || entered }

    var body: some View {
        HStack(spacing: 12) {
            illustration
                .frame(width: 52, height: 44)
                .scaleEffect(settled ? 1 : (change.connected ? 0.78 : 0.92))
                .rotationEffect(.degrees(settled ? 0 : (change.connected ? -12 : -4)))
                .offset(x: settled ? 0 : -10, y: settled ? 0 : 3)
                .opacity(settled ? 1 : 0.65)
                .accessibilityHidden(true)
            VStack(alignment: .center, spacing: 2) {
                Text(change.device.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(change.connected ? tr("Connected") : tr("Disconnected"))
                    .font(.caption).foregroundStyle(.secondary)
                if change.connected { batteryValues }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
        .accessibilityElement(children: .combine)
        .task {
            guard !reduceMotion else { entered = true; return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(change.connected ? .spring(duration: 0.5, bounce: 0.2) : .easeOut(duration: 0.25)) {
                entered = true
            }
        }
    }

    @ViewBuilder private var illustration: some View {
        if change.device.appearance == .headphones {
            // Independent symbolic earbuds, not an inferred AirPods model or a copied product asset.
            HStack(spacing: 4) {
                EarbudGlyph().rotationEffect(.degrees(-10))
                EarbudGlyph().scaleEffect(x: -1, y: 1).rotationEffect(.degrees(10))
            }
        } else {
            Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 27))
        }
    }

    @ViewBuilder private var batteryValues: some View {
        let battery = change.device.battery
        HStack(spacing: 8) {
            if battery.left == nil && battery.right == nil, let single = battery.single {
                batteryValue(tr("Battery"), value: single)
            }
            if let left = battery.left { batteryValue(tr("L"), value: left) }
            if let right = battery.right { batteryValue(tr("R"), value: right) }
            if let caseLevel = battery.caseLevel { batteryValue(tr("Case"), value: caseLevel) }
            if battery == PeripheralBattery() { Text(tr("Battery unavailable")) }
        }
        .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func batteryValue(_ label: String, value: Int) -> some View {
        HStack(spacing: 2) {
            Text(label)
            Text(Double(value) / 100, format: .percent.precision(.fractionLength(0)))
        }
    }
}

private struct EarbudGlyph: View {
    var body: some View {
        ZStack(alignment: .top) {
            Capsule().fill(.white).frame(width: 7, height: 29).offset(x: 4, y: 8)
            Ellipse().fill(.white).frame(width: 19, height: 15)
                .overlay { Ellipse().fill(.black.opacity(0.8)).frame(width: 5, height: 8).offset(x: -4) }
            Capsule().fill(.black.opacity(0.22)).frame(width: 2, height: 8).offset(x: 4, y: 24)
        }
        .frame(width: 21, height: 40)
    }
}
