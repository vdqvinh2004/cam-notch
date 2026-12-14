import SwiftUI
import CamNotchCore

struct ConnectivitySettingsControls: View {
    @Bindable var provider: ConnectivityProvider

    var body: some View {
        Section {
            Text(provider.status)
            if provider.requested {
                Button(tr("Stop Monitoring")) { provider.disable() }
                Toggle(tr("Connection notices"), isOn: $provider.noticesEnabled)
            } else {
                Button(tr("Enable Monitoring")) { provider.start() }
            }
        } header: {
            Text(tr("Bluetooth connectivity"))
        } footer: {
            Text(tr("Enabling may ask for Bluetooth access. Only devices already paired with this Mac are read: nothing is scanned, paired or rerouted, and names stay in memory. Monitoring resumes at launch once access is granted."))
        }
        if provider.requested {
            Section {
                if provider.devices.isEmpty {
                    Text(tr("No connected devices reported, or Bluetooth is unavailable."))
                        .foregroundStyle(.secondary)
                }
                ForEach(provider.devices) { device in
                    // One row: the device, then its levels (L 40%  R 26%  Case 80%).
                    LabeledContent {
                        let battery = device.battery
                        if battery == PeripheralBattery() {
                            Text(tr("Battery unavailable"))
                        } else {
                            HStack(spacing: 10) {
                                if let value = battery.single { level(nil, spoken: tr("Device"), value: value) }
                                if let value = battery.left { level(tr("L"), spoken: tr("Left"), value: value) }
                                if let value = battery.right { level(tr("R"), spoken: tr("Right"), value: value) }
                                if let value = battery.caseLevel { level(tr("Case"), spoken: tr("Case"), value: value) }
                            }
                        }
                    } label: {
                        // A fixed icon column, so names line up whatever the symbol's width.
                        Label { Text(device.name).lineLimit(1).truncationMode(.middle) } icon: {
                            Image(systemName: device.symbol).frame(width: 22)
                        }
                    }
                }
            } header: {
                Text(tr("Connected devices"))
            } footer: {
                Text(tr("Levels come from macOS and may be out of date; an unknown level shows as unavailable."))
            }
        }
    }

    /// A short tag and the level; VoiceOver reads the whole word ("Left, 40%").
    private func level(_ tag: String?, spoken: String, value: Int) -> some View {
        let percent = Text(Double(value) / 100, format: .percent.precision(.fractionLength(0)))
        return HStack(spacing: 3) {
            if let tag { Text(tag).foregroundStyle(.secondary) }
            percent.monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(percent)
    }
}
