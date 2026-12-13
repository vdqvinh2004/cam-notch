import SwiftUI
import CamNotchCore

struct ConnectivitySettingsControls: View {
    @Bindable var provider: ConnectivityProvider

    var body: some View {
        Section(tr("Bluetooth connectivity")) {
            Text(provider.status)
            if provider.requested {
                Button(tr("Stop Monitoring")) { provider.disable() }
                Toggle(tr("Connection notices"), isOn: $provider.noticesEnabled)
            } else {
                Button(tr("Enable Monitoring")) { provider.start() }
            }
            Text(tr("Enable may request Bluetooth access. Reads paired devices known to macOS without scanning, pairing, playback or audio-route changes. Device names and identifiers stay in memory. Your choice is saved; monitoring resumes at launch only when Bluetooth access is already granted."))
                .font(.caption).foregroundStyle(.secondary)
        }
        if provider.requested {
            Section(tr("Connected devices")) {
                if provider.devices.isEmpty {
                    Text(tr("No connected devices reported, or Bluetooth is unavailable."))
                        .foregroundStyle(.secondary)
                }
                ForEach(provider.devices) { device in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(device.name, systemImage: "antenna.radiowaves.left.and.right").lineLimit(2)
                        if let value = device.battery.single { battery(tr("Device"), value: value) }
                        if let value = device.battery.left { battery(tr("Left"), value: value) }
                        if let value = device.battery.right { battery(tr("Right"), value: value) }
                        if let value = device.battery.caseLevel { battery(tr("Case"), value: value) }
                        if device.battery == PeripheralBattery() {
                            Text(tr("Battery unavailable")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text(tr("Battery values are system-reported and may be cached; freshness cannot be verified. Missing or ambiguous values remain unavailable. No AirPods model is inferred from a device name."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func battery(_ title: String, value: Int) -> some View {
        LabeledContent(title) { Text(Double(value) / 100, format: .percent.precision(.fractionLength(0))).monospacedDigit() }
            .font(.caption)
    }
}
