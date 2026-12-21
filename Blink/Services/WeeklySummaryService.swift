import Foundation
import UserNotifications

@MainActor
final class WeeklySummaryService: NSObject {

    static let shared = WeeklySummaryService()

    nonisolated private static let notificationIdentifier = "blink-weekly-summary"
    nonisolated private static let categoryIdentifier = "BLINK_WEEKLY_SUMMARY"
    nonisolated private static let viewDashboardActionIdentifier = "VIEW_DASHBOARD"

    private override init() {
        super.init()
    }

    // MARK: - Setup

    func start() {
        registerNotificationCategory()
        UNUserNotificationCenter.current().delegate = self
        reschedule()
    }

    // MARK: - Scheduling

    func reschedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationIdentifier])

        guard Settings.shared.weeklySummaryEnabled else { return }

        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            Task { @MainActor in
                guard Settings.shared.weeklySummaryEnabled else { return }
                self.scheduleNextNotification()
            }
        }
    }

    private func scheduleNextNotification() {
        let settings = Settings.shared

        var dateComponents = DateComponents()
        dateComponents.weekday = settings.weeklySummaryDay
        dateComponents.hour = settings.weeklySummaryHour
        dateComponents.minute = settings.weeklySummaryMinute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let content = UNMutableNotificationContent()
        content.title = "Blink Weekly Summary"
        content.body = Self.reminderText
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier

        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                print("[WeeklySummaryService] Failed to schedule: \(error)")
            } else {
                let dayName = Calendar.current.weekdaySymbols[settings.weeklySummaryDay - 1]
                let hour = settings.weeklySummaryHour
                let minute = settings.weeklySummaryMinute
                print("[WeeklySummaryService] Scheduled for \(dayName) at \(hour):\(String(format: "%02d", minute))")
            }
        }
    }

    private func registerNotificationCategory() {
        let viewAction = UNNotificationAction(
            identifier: Self.viewDashboardActionIdentifier,
            title: "View Week",
            options: [.foreground]
        )

        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [viewAction],
            intentIdentifiers: []
        )

        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { existing in
            var updated = existing.filter { $0.identifier != Self.categoryIdentifier }
            updated.insert(category)
            center.setNotificationCategories(updated)
        }
    }

    static let reminderText = "Open Week to see your focus time, breaks and reminders for the previous seven days."
}

extension WeeklySummaryService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let manual = notification.request.identifier.hasPrefix("blink-manual-")
        Task { @MainActor in
            completionHandler(!manual && CallDetector.shared.isScreenSharing ? [] : [.banner, .sound])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.identifier
        guard id == Self.notificationIdentifier || id == Self.notificationIdentifier + "-fresh" else {
            completionHandler()
            return
        }

        let deliveryDate = response.notification.date
        let actionId = response.actionIdentifier
        let shouldOpenDashboard = actionId == UNNotificationDefaultActionIdentifier
            || actionId == Self.viewDashboardActionIdentifier

        Task { @MainActor in
            if shouldOpenDashboard {
                DashboardWindowController.shared.showDashboard(tab: .week, weekEndingBefore: deliveryDate)
            }
        }

        completionHandler()
    }
}
