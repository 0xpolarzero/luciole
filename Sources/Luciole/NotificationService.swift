import Foundation
import UserNotifications

@MainActor
final class NotificationService {
    private let isBundledApp: Bool
    private var requestedAuthorization = false

    init() {
        self.isBundledApp = Bundle.main.bundleURL.pathExtension == "app" &&
            Bundle.main.bundleIdentifier != nil
    }

    func requestPermissionIfNeeded() {
        guard isBundledApp, !requestedAuthorization else { return }
        requestedAuthorization = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func send(title: String, body: String) {
        guard isBundledApp else { return }
        requestPermissionIfNeeded()

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "luciole.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
