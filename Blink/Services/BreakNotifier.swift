import Foundation
import UserNotifications

/// Production notifier - posts through `UNUserNotificationCenter`.
struct SystemBreakNotifier: BreakNotifying {
    func sendBreakNotification(soundEnabled: Bool, allowDuringShare: Bool) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Time for a break"
            content.body = "Look away from the screen. Blink. Breathe."
            content.sound = soundEnabled ? .default : nil
            let prefix = allowDuringShare ? "blink-manual-" : "blink-break-"
            let request = UNNotificationRequest(
                identifier: prefix + UUID().uuidString,
                content: content,
                trigger: nil
            )
            Task { @MainActor in
                // History counts requests, not delivery. If sharing began during
                // authorization, drop the prompt instead of interrupting the presenter.
                guard allowDuringShare || !CallDetector.shared.isScreenSharing else { return }
                try? await center.add(request)
            }
        }
    }
}
