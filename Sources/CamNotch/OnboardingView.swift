import SwiftUI
import UserNotifications

/// First launch: what CamNotch does locally, and the one permission worth asking up front (notifications).
struct OnboardingView: View {
    let model: AppModel
    let done: () -> Void
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Welcome to CamNotch")).font(.title2.bold())
            Text(tr("Live activities, alerts and quick tools around the notch, on this Mac only, without an account."))
                .foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("Notifications"), systemImage: "bell.badge").font(.headline)
                    Text(tr("Low-battery warnings can also appear as system notifications. Calendar event notices are separate and off until you turn them on."))
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        LabeledContent(tr("Status"), value: NotificationManager.label(for: status))
                        Spacer()
                        Button(status == .notDetermined ? tr("Enable Notifications…") : tr("Refresh Status")) {
                            Task {
                                if status == .notDetermined { _ = await NotificationManager.shared.requestAuthorization() }
                                status = await NotificationManager.shared.authorizationStatus()
                            }
                        }
                    }
                }.padding(4)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("Calendar, weather and Bluetooth only after you connect them"), systemImage: "hand.raised")
                    Label(tr("No audio capture starts on its own"), systemImage: "waveform.slash")
                    Label(tr("No account, licence or CamNotch server"), systemImage: "network.slash")
                }.font(.callout).foregroundStyle(.secondary).padding(4)
            }
            HStack {
                Text(tr("You can change these any time in Settings."))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Continue")) {
                    model.completeOnboarding()
                    done()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, alignment: .leading)
        .task { status = await NotificationManager.shared.authorizationStatus() }
    }
}
