import Foundation

/// Pure presentation logic for the Today dashboard tab.
///
/// Extracted from `TodayView` so the stat, formatting, and event→row mapping
/// rules are unit-testable without rendering the view.
struct TodayStats {
    let focusTimeSeconds: Int
    let sessionsCompleted: Int
    let breaksCompleted: Int
    let breaksSkipped: Int

    let snoozeTaps: Int
    let notificationRequests: Int
    let callReminders: Int
    let hasRecords: Bool

    var outcomeCount: Int { breaksCompleted + breaksSkipped }
    var result: String {
        outcomeCount == 0 ? "No timed results" : "\(breaksCompleted) of \(outcomeCount) finished"
    }

    init(events: [SessionEvent]) {
        snoozeTaps = events.filter { $0.type == .breakSnoozed }.count
        notificationRequests = events.filter { $0.type == .notificationRequested }.count
        callReminders = events.filter { $0.type == .inCallNudgeShown }.count
        hasRecords = events.contains {
            switch $0.type {
            case .sessionCompleted, .sessionReset, .breakStarted, .breakCompleted, .breakSkipped,
                 .breakSnoozed, .notificationRequested, .inCallNudgeShown: return true
            default: return false
            }
        }
        focusTimeSeconds = events
            .filter { $0.type == .sessionCompleted || $0.type == .sessionReset }
            .compactMap { $0.durationSeconds }
            .reduce(0, +)
        sessionsCompleted = events.filter { $0.type == .sessionCompleted }.count
        breaksCompleted = events.filter { $0.type == .breakCompleted }.count
        breaksSkipped = events.filter { $0.type == .breakSkipped }.count
    }

    /// No percentage exists until a timed break finishes or is skipped.
    var breakCompliancePercent: Int? {
        let total = breaksCompleted + breaksSkipped
        guard total > 0 else { return nil }
        return Int((Double(breaksCompleted) / Double(total)) * 100)
    }

    var focusTimeFormatted: String {
        let hours = focusTimeSeconds / 3600
        let minutes = (focusTimeSeconds % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    static func sessionLogEntries(from events: [SessionEvent]) -> [SessionLogEntry] {
        var entries: [SessionLogEntry] = []
        for event in events {
            guard let type = event.type else { continue }
            switch type {
            case .sessionCompleted:
                let duration = (event.durationSeconds ?? 0) / 60
                entries.append(SessionLogEntry(
                    timestamp: event.timestamp,
                    icon: "✅",
                    description: "\(duration)m focus recorded"
                ))
            case .sessionReset:
                let duration = (event.durationSeconds ?? 0) / 60
                let reason: String
                switch event.reason {
                case "idle_timeout": reason = "idle reset"
                case "app_quit": reason = "app quit"
                default: reason = "manual restart"
                }
                entries.append(SessionLogEntry(
                    timestamp: event.timestamp,
                    icon: "↩️",
                    description: "\(duration)m focus → \(reason)"
                ))
            case .breakCompleted:
                entries.append(SessionLogEntry(
                    timestamp: event.timestamp,
                    icon: "👁",
                    description: "Break timer finished"
                ))
            case .breakSkipped:
                entries.append(SessionLogEntry(
                    timestamp: event.timestamp,
                    icon: "⚠️",
                    description: "Break skipped"
                ))
            case .notificationRequested:
                entries.append(SessionLogEntry(timestamp: event.timestamp, icon: "🔔", description: "Notification requested"))
            case .inCallNudgeShown:
                entries.append(SessionLogEntry(timestamp: event.timestamp, icon: "💬", description: "Call reminder"))
            case .breakStarted:
                // Older versions used the same event for timers and notification requests.
                entries.append(SessionLogEntry(timestamp: event.timestamp, icon: "◷", description: "Break reminder"))
            case .breakSnoozed:
                entries.append(SessionLogEntry(
                    timestamp: event.timestamp,
                    icon: "💤",
                    description: "Break snoozed"
                ))
            default:
                break
            }
        }
        return entries
    }

    static func timelineSegments(from events: [SessionEvent]) -> [TimelineSegment] {
        var segments: [TimelineSegment] = []
        var pauses: [(Date, Date)] = []
        var pausedAt: Date?
        for event in events.sorted(by: { $0.timestamp < $1.timestamp }) {
            switch event.type {
            case .pauseToggled:
                if event.reason == "paused" { pausedAt = event.timestamp }
                if event.reason == "resumed", let start = pausedAt {
                    pauses.append((start, event.timestamp))
                    pausedAt = nil
                }
            case .sessionCompleted, .sessionReset:
                // Walk backwards through recorded work, leaving known pauses empty.
                var end = pausedAt ?? event.timestamp
                var remaining = Double(event.durationSeconds ?? 0)
                for (start, resume) in pauses.reversed() where remaining > 0 {
                    let duration = min(remaining, max(0, end.timeIntervalSince(resume)))
                    if duration > 0 {
                        segments.append(TimelineSegment(startTime: end.addingTimeInterval(-duration),
                                                        endTime: end, type: .focus))
                    }
                    remaining -= duration
                    end = start
                }
                if remaining > 0 {
                    segments.append(TimelineSegment(startTime: end.addingTimeInterval(-remaining),
                                                    endTime: end, type: .focus))
                }
                pauses.removeAll()
                pausedAt = nil
            case .breakCompleted:
                if let duration = event.durationSeconds {
                    let start = event.timestamp.addingTimeInterval(-Double(duration))
                    segments.append(TimelineSegment(
                        startTime: start,
                        endTime: event.timestamp,
                        type: .breakTime
                    ))
                }
            default:
                break
            }
        }
        return segments.sorted { $0.startTime < $1.startTime }
    }
}
