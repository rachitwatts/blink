import XCTest
@testable import Blink

@MainActor
final class WeeklySummaryServiceTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    func testSevenCompleteLocalDatesAcrossSpringClockChange() {
        let delivery = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 9))!
        let period = HistoryPeriod(endingBefore: delivery, calendar: calendar)
        XCTAssertEqual(period.dates.map { calendar.component(.day, from: $0) }, Array(2...8))
        XCTAssertEqual(period.interval.duration, 167 * 3600)
        XCTAssertTrue(period.contains(SessionEvent(eventType: .breakSkipped, timestamp: period.interval.start)))
        XCTAssertFalse(period.contains(SessionEvent(eventType: .breakSkipped, timestamp: period.interval.end)))
        XCTAssertTrue(WeeklySummaryService.reminderText.contains("Week"))
        XCTAssertFalse(WeeklySummaryService.reminderText.contains("grade"))
    }

    func testDifferentDayVolumesDoNotReceiveEqualWeight() {
        let period = HistoryPeriod(endingBefore: Date())
        let events = [SessionEvent(eventType: .breakCompleted, timestamp: period.dates[0])] +
            (0..<9).map { _ in SessionEvent(eventType: .breakSkipped, timestamp: period.dates[1]) }
        let report = WeekReport(period: period, events: events)
        XCTAssertEqual(report.days.count, 7)
        XCTAssertEqual(report.totals.result, "1 of 10 finished")
        XCTAssertEqual(report.totals.breakCompliancePercent, 10)
        XCTAssertFalse(report.days[2].stats.hasRecords)
    }

    func testRemindersAreNotTimedResults() {
        let types: [EventType] = [.inCallNudgeShown, .notificationRequested, .breakStarted, .breakSnoozed, .breakSnoozed]
        let events = types.map { SessionEvent(eventType: $0) }
        let stats = TodayStats(events: events)
        XCTAssertTrue(stats.hasRecords)
        XCTAssertEqual(stats.callReminders, 1)
        XCTAssertEqual(stats.notificationRequests, 1)
        XCTAssertEqual(stats.snoozeTaps, 2)
        XCTAssertEqual(stats.outcomeCount, 0)
        XCTAssertNil(stats.breakCompliancePercent)
        XCTAssertEqual(EyeHealthCalculator.calculate(from: events).grade, "—")
        XCTAssertEqual(TodayStats.sessionLogEntries(from: events).count, 5)
    }

    func testPauseLeavesGapInTimeline() {
        let start = Date()
        let segments = TodayStats.timelineSegments(from: [
            SessionEvent(eventType: .pauseToggled, timestamp: start.addingTimeInterval(900), reason: "paused"),
            SessionEvent(eventType: .pauseToggled, timestamp: start.addingTimeInterval(1500), reason: "resumed"),
            SessionEvent(eventType: .sessionCompleted, timestamp: start.addingTimeInterval(2100), durationSeconds: 1500)
        ])
        XCTAssertEqual(segments.map { $0.startTime.timeIntervalSince(start) }, [0, 1500])
        XCTAssertEqual(segments.map { $0.endTime.timeIntervalSince(start) }, [900, 2100])
    }
}
