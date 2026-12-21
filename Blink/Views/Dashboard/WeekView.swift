import SwiftUI

/// Half-open dates keep midnight events in exactly one local day.
struct HistoryPeriod {
    let interval: DateInterval
    let calendar: Calendar

    init(endingBefore date: Date, days: Int = 7, calendar: Calendar = .current) {
        self.calendar = calendar
        let end = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: -days, to: end)!
        interval = DateInterval(start: start, end: end)
    }

    var dates: [Date] {
        var date = interval.start
        var result: [Date] = []
        while date < interval.end {
            result.append(date)
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        return result
    }

    func contains(_ event: SessionEvent) -> Bool {
        event.timestamp >= interval.start && event.timestamp < interval.end
    }

    var title: String {
        let format = Date.FormatStyle().month(.abbreviated).day().year()
        return interval.start.formatted(format) + " – " + interval.end.addingTimeInterval(-1).formatted(format)
    }
}

struct HistorySummary: View {
    let stats: TodayStats

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                metric(stats.focusTimeFormatted, "Focus")
                metric("\(stats.breaksCompleted)", "Timers finished")
                metric("\(stats.breaksSkipped)", "Skipped")
                metric("\(stats.snoozeTaps)", "Snooze taps")
            }
            Divider()
            HStack(spacing: 20) {
                Label(stats.callReminders == 1 ? "1 call reminder" : "\(stats.callReminders) call reminders", systemImage: "phone")
                Label(stats.notificationRequests == 1 ? "1 notification request" : "\(stats.notificationRequests) notification requests", systemImage: "bell")
            }.foregroundStyle(.secondary).font(.callout)
        }
        .padding(16)
        .background(Color.accentColor.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(name).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct WeekView: View {
    var endingBefore: Date?
    @State private var events: [SessionEvent] = []
    @State private var now = Date()
    @ObservedObject private var service = AnalyticsService.shared

    private var period: HistoryPeriod { HistoryPeriod(endingBefore: endingBefore ?? now) }

    var body: some View {
        ScrollView {
            WeekReport(period: period, events: events).padding(20)
        }
        .onAppear { reload() }
        .onChange(of: service.revision) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in reload() }
    }

    private func reload() {
        now = Date()
        events = service.eventsForDateRange(from: period.interval.start, to: period.interval.end)
    }
}

struct WeekReport: View {
    let period: HistoryPeriod
    let totals: TodayStats
    let days: [Day]
    @State private var selection: Date?

    struct Day: Identifiable {
        let id: Date
        let events: [SessionEvent]
        let stats: TodayStats
    }

    init(period: HistoryPeriod, events: [SessionEvent]) {
        self.period = period
        let included = events.filter(period.contains)
        totals = TodayStats(events: included)
        let groups = Dictionary(grouping: included) { period.calendar.startOfDay(for: $0.timestamp) }
        days = period.dates.map { date in
            let rows = groups[date] ?? []
            return Day(id: date, events: rows, stats: TodayStats(events: rows))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(period.title).font(.title2.weight(.semibold))
                Spacer()
                Text(totals.result).foregroundStyle(.secondary)
            }
            HistorySummary(stats: totals)
            if !totals.hasRecords {
                Text("No activity recorded for these dates.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                HStack {
                    Text("Day").frame(width: 106, alignment: .leading)
                    Text("Focus")
                    Spacer()
                    Text("Timed breaks").frame(width: 140, alignment: .leading)
                    Text("Snooze taps").frame(width: 82, alignment: .trailing)
                    Color.clear.frame(width: 12, height: 1)
                }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.bottom, 7)
                ForEach(days) { day in
                    Divider()
                    Button {
                        selection = selection == day.id ? nil : day.id
                    } label: {
                        row(day)
                    }
                    .buttonStyle(.plain)
                    .disabled(!day.stats.hasRecords)
                    .accessibilityHint(day.stats.hasRecords ? "Show or hide the day’s records" : "")
                    if selection == day.id && day.stats.hasRecords {
                        SessionLogView(entries: TodayStats.sessionLogEntries(from: day.events))
                    }
                }
            }
            if totals.hasRecords {
                Text("Select a day for details. Snooze taps can repeat on the same break.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ day: Day) -> some View {
        let stats = day.stats
        let peak = max(1, days.map { $0.stats.focusTimeSeconds }.max() ?? 0)
        return HStack {
            Text(day.id, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                .frame(width: 106, alignment: .leading)
            if stats.hasRecords {
                Text(stats.focusTimeFormatted).frame(width: 65, alignment: .leading)
                GeometryReader { proxy in
                    Capsule().fill(Color.accentColor.opacity(0.12))
                    Capsule().fill(Color.accentColor)
                        .frame(width: proxy.size.width * CGFloat(stats.focusTimeSeconds) / CGFloat(peak))
                }.frame(height: 6).accessibilityHidden(true)
                Text(stats.result).frame(width: 140, alignment: .leading)
                Text("\(stats.snoozeTaps)").frame(width: 82, alignment: .trailing)
            } else {
                Text("No records").foregroundStyle(.secondary)
                Spacer()
            }
            Image(systemName: selection == day.id ? "chevron.down" : "chevron.right")
                .font(.caption).frame(width: 12).opacity(stats.hasRecords ? 0.65 : 0)
        }
        .monospacedDigit().frame(minHeight: 39).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
