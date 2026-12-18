import Foundation
import UserNotifications

/// Daily, repeating "log your meal" nudges. All scheduling is local.
enum Reminders {
    static let kinds: [MealKind] = [.breakfast, .lunch, .dinner]

    static func defaultMinutes(for kind: MealKind) -> Int {
        switch kind {
        case .breakfast: 8 * 60 + 30
        case .lunch: 12 * 60 + 30
        default: 19 * 60
        }
    }

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    static func schedule(_ kind: MealKind, minutesAfterMidnight minutes: Int) async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "\(kind.title) time")
        content.body = String(localized: "Snap a quick photo of what you're eating.")
        content.sound = .default

        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: identifier(kind), content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func cancel(_ kind: MealKind) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(kind)])
    }

    private static func identifier(_ kind: MealKind) -> String { "reminder.\(kind.rawValue)" }
}
