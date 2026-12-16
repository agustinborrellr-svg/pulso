import Foundation
import UserNotifications
import UIKit
import PulseFeatures

/// Local notifications: delivers / schedules the alert engine's output, the alarm categories with
/// snooze / stop buttons, and the iPhone alarm backup when AlarmKit isn't available.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    enum Category {
        static let alarm = "PULSO_ALARM"
        /// Snooze confirmations: same buttons as `alarm`, but swiping it away does not stop the alarm.
        static let alarmInfo = "PULSO_ALARM_INFO"
        static let alert = "PULSO_ALERT"
        static let breathe = "PULSO_BREATHE"
        /// "¿Siesta o sueño?" with one button per answer.
        static let sleepQuestion = "PULSO_SLEEP_QUESTION"
    }

    enum Action {
        static let snooze = "SNOOZE"
        static let stop = "STOP"
        static let breathe = "BREATHE"
        static let wasNap = "WAS_NAP"
        static let wasSleep = "WAS_SLEEP"
    }

    /// (actionIdentifier, categoryIdentifier, request identifier) — called on the main queue.
    var onAction: ((String, String, String) -> Void)?

    private let center = UNUserNotificationCenter.current()

    func setup() {
        center.delegate = self
        let snooze = UNNotificationAction(identifier: Action.snooze, title: "Posponer", options: [])
        let stop = UNNotificationAction(identifier: Action.stop, title: "Apagar", options: [.destructive])
        let breathe = UNNotificationAction(identifier: Action.breathe, title: "Respirar 1 min", options: [.foreground])
        let wasNap = UNNotificationAction(identifier: Action.wasNap, title: "Fue una siesta", options: [])
        let wasSleep = UNNotificationAction(identifier: Action.wasSleep, title: "Era mi sueño", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Category.alarm, actions: [snooze, stop], intentIdentifiers: [], options: [.customDismissAction]),
            UNNotificationCategory(identifier: Category.alarmInfo, actions: [snooze, stop], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.alert, actions: [], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.breathe, actions: [breathe], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.sleepQuestion, actions: [wasNap, wasSleep], intentIdentifiers: [], options: []),
        ])
    }

    func requestAuthorization(_ done: ((Bool) -> Void)? = nil) {
        if AppMode.screenshots { return }
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            DispatchQueue.main.async { done?(granted) }
        }
    }

    /// Adds a request, asking for permission first if the user has never been asked (so the
    /// confirmations and alerts work even if Despertador / Avisos were never opened).
    private func add(_ request: UNNotificationRequest) {
        // The screenshot run must not stop on the system permission prompt.
        if AppMode.screenshots { return }
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else {
                self.center.add(request)
                return
            }
            self.center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                if granted { self.center.add(request) }
            }
        }
    }

    // MARK: Alerts

    func deliver(_ alert: PlannedAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.threadIdentifier = alert.kind.rawValue
        content.categoryIdentifier = alert.kind == .stress ? Category.breathe : Category.alert
        content.interruptionLevel = alert.timeSensitive ? .timeSensitive : .active
        var trigger: UNNotificationTrigger?
        if let at = alert.fireAt {
            let delay = TimeInterval(at) - Date().timeIntervalSince1970
            if delay > 1 { trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) }
        }
        add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
    }

    /// Removes pending (not yet shown) requests whose identifier starts with `prefix`.
    func cancelPending(prefix: String) {
        center.getPendingNotificationRequests { requests in
            let ids = requests.map { $0.identifier }.filter { $0.hasPrefix(prefix) }
            self.center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// Ids of pending requests (to avoid rescheduling the same thing over and over).
    func pendingIDs(_ done: @escaping (Set<String>) -> Void) {
        center.getPendingNotificationRequests { r in
            let ids = Set(r.map { $0.identifier })
            DispatchQueue.main.async { done(ids) }
        }
    }

    /// Immediate notification (alarm banners, confirmations).
    func now(_ title: String, _ body: String, id: String = UUID().uuidString, category: String = Category.alert,
             timeSensitive: Bool = false, sound: Bool = true, url: URL? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // Tapping it opens this address (e.g. a Shortcut, which iOS only runs with the app in front).
        if let url { content.userInfo["openURL"] = url.absoluteString }
        content.categoryIdentifier = category
        content.interruptionLevel = timeSensitive ? .timeSensitive : .active
        if sound { content.sound = .default }
        add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    // MARK: Alarm backup (fallback when AlarmKit isn't available)

    /// A burst of loud notifications, one a minute, starting at `date`.
    func scheduleAlarmBurst(at date: Date, title: String, count: Int = 5) {
        // Removed by fixed ids, queued before the adds: a get-then-remove would land after the adds and delete the
        // new requests (same ids).
        center.removePendingNotificationRequests(withIdentifiers: Self.burstIDs)
        for i in 0..<min(count, Self.burstIDs.count) {
            let fire = date.addingTimeInterval(Double(i) * 60)
            let delay = fire.timeIntervalSinceNow
            guard delay > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = i == 0 ? "Es hora de levantarse. Toca para apagar o posponer." : "La alarma sigue sonando (\(i + 1) de \(count))."
            content.sound = .default
            content.categoryIdentifier = Category.alarm
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            center.add(UNNotificationRequest(identifier: "pulso.backup.\(i)", content: content, trigger: trigger))
        }
    }

    /// Removes notifications already shown (and pending ones) with these identifiers.
    func remove(_ ids: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Every id a burst can use ("pulso.backup.0" …).
    private static let burstIDs = (0..<10).map { "pulso.backup.\($0)" }

    func cancelAlarmBurst() {
        center.removePendingNotificationRequests(withIdentifiers: Self.burstIDs)
        removeDeliveredAlarmBurst()
    }

    /// Clears burst notifications already shown, leaving pending ones (they may belong to the next alarm).
    func removeDeliveredAlarmBurst() {
        center.getDeliveredNotifications { list in
            let ids = list.map { $0.request.identifier }.filter { $0.hasPrefix("pulso.backup.") }
            self.center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    // MARK: Delegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let category = response.notification.request.content.categoryIdentifier
        let id = response.notification.request.identifier
        let open = (response.notification.request.content.userInfo["openURL"] as? String).flatMap(URL.init(string:))
        DispatchQueue.main.async {
            if let open, action == UNNotificationDefaultActionIdentifier { UIApplication.shared.open(open) }
            self.onAction?(action, category, id)
            completionHandler()
        }
    }
}
