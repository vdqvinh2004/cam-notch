import Foundation
import UserNotifications

/// System notification delivery for low-battery and opt-in calendar notices.
/// Posts only after the user grants authorization in the onboarding/Settings flow.
@MainActor
final class NotificationManager {
    static let shared = NotificationManager()
    private init() {}

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func label(for status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional: tr("On")
        case .denied: tr("Blocked — enable in System Settings")
        case .notDetermined: tr("Not set up")
        @unknown default: tr("Unknown")
        }
    }

    func post(title: String, body: String) {
        Task { [title, body] in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
