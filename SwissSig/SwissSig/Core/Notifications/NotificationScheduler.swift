import Foundation
import UserNotifications

enum NotificationScheduler {
    private static let morningDigestID = "morning-digest"

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            scheduleMorningDigest()
        }
    }

    static func scheduleMorningDigest(hour: Int = 8, minute: Int = 0) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [morningDigestID])

        let content = UNMutableNotificationContent()
        content.title = "Hot news is ready"
        content.body = "Open SwissSig for this morning's top headlines."
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(identifier: morningDigestID, content: content, trigger: trigger)
        center.add(request)
    }
}
