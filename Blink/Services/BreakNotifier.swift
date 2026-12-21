import Foundation
import UserNotifications
import Combine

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
                // A call can start while macOS is asking for authorization.
                // Keep the requested reminder pending until the interruption ends.
                if !allowDuringShare && CallDetector.shared.isOnCall {
                    for await context in CallDetector.shared.$callContext.values {
                        if context == .none { break }
                    }
                }
                try? await center.add(request)
            }
        }
    }
}
