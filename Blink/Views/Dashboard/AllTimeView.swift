import SwiftUI

struct AllTimeView: View {
    @State private var totalFocusSeconds = 0
    @State private var totalSessions = 0
    @ObservedObject private var service = AnalyticsService.shared
    @State private var heatmapDays: [HeatmapDay] = []
    @State private var heatmapMode: HeatmapMode = .sessions
    @State private var firstEventDate: Date?
    @State private var currentStreak = 0
    @State private var bestStreak = 0
    @State private var bestDaySeconds = 0
    @State private var bestDayDate: Date?
    @State private var allTimeEvents: [SessionEvent] = []

    var body: some View {
        content.onAppear { loadData() }.onChange(of: service.revision) { loadData() }
    }

    @ViewBuilder private var content: some View {
        if !TodayStats(events: allTimeEvents).hasRecords {
            VStack(spacing: 12) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 48))
                    .foregroundColor(.secondary)
                Text("No Analytics Data")
                    .font(.headline)
                Text("Complete your first focus session to start tracking.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let firstDate = firstEventDate {
                        Text("Since \(firstDate, format: .dateTime.month().day().year())")
                            .font(.title2)
                            .fontWeight(.semibold)
                    } else {
                        Text("All Time")
                            .font(.title2)
                            .fontWeight(.semibold)
                    }

                    HistorySummary(stats: TodayStats(events: allTimeEvents))
                    Text("\(totalSessions) work sessions").foregroundStyle(.secondary)
                    HeatmapView(days: heatmapDays, mode: $heatmapMode)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Insights")
                            .font(.headline)

                        if let bestDate = bestDayDate {
                            Text("Longest focus time: \(formatDuration(bestDaySeconds)) (\(bestDate, format: .dateTime.month().day()))")
                                .font(.callout)
                                .foregroundColor(.secondary)
                        }

                        Text("Current Streak: \(currentStreak) days with 4+ sessions")
                            .font(.callout)
                            .foregroundColor(.secondary)

                        Text("Best Streak: \(bestStreak) days")
                            .font(.callout)
                            .foregroundColor(.secondary)

                        if totalSessions > 0 {
                            let daySpan = (Calendar.current.dateComponents([.day], from: firstEventDate ?? Date(), to: Date()).day ?? 0) + 1
                            let avgPerDay = totalFocusSeconds / max(1, daySpan)
                            Text("Avg Focus/Day: \(formatDuration(avgPerDay))")
                                .font(.callout)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding()
                    .background(Color.platformControlBackground)
                    .cornerRadius(8)

                    Spacer()
                }
                .padding(20)
            }

        }
    }

    private func loadData() {
        let allEvents = AnalyticsService.shared.allEvents()
        allTimeEvents = allEvents

        guard !allEvents.isEmpty else {
            totalFocusSeconds = 0
            totalSessions = 0
            heatmapDays = []
            firstEventDate = nil
            currentStreak = 0
            bestStreak = 0
            bestDaySeconds = 0
            bestDayDate = nil
            return
        }

        firstEventDate = allEvents.first?.timestamp

        totalFocusSeconds = allEvents
            .filter { $0.type == .sessionCompleted || $0.type == .sessionReset }
            .compactMap { $0.durationSeconds }
            .reduce(0, +)

        totalSessions = allEvents.filter { $0.type == .sessionCompleted }.count

        buildHeatmapData(from: allEvents)
        calculateStreaksAndBestDay(from: allEvents)
    }

    private func buildHeatmapData(from events: [SessionEvent]) {
        let calendar = Calendar.current

        // Group events by day
        var daySessionCounts: [Date: Int] = [:]
        var dayEvents: [Date: [SessionEvent]] = [:]

        for event in events {
            let day = calendar.startOfDay(for: event.timestamp)
            dayEvents[day, default: []].append(event)
            if event.type == .sessionCompleted {
                daySessionCounts[day, default: 0] += 1
            }
        }

        // Build last 90 days of heatmap with daily counts
        let today = calendar.startOfDay(for: Date())
        var days: [HeatmapDay] = []

        for dayOffset in (0..<90).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            let sessionCount = daySessionCounts[date] ?? 0

            let finished = TodayStats(events: dayEvents[date] ?? []).breaksCompleted
            days.append(HeatmapDay(date: date, value: sessionCount, finished: finished))
        }

        heatmapDays = days
    }

    private func calculateStreaksAndBestDay(from events: [SessionEvent]) {
        let calendar = Calendar.current

        var dayFocusSeconds: [Date: Int] = [:]
        var daySessionCounts: [Date: Int] = [:]

        for event in events {
            let day = calendar.startOfDay(for: event.timestamp)

            if event.type == .sessionCompleted {
                daySessionCounts[day, default: 0] += 1
            }

            if event.type == .sessionCompleted || event.type == .sessionReset {
                dayFocusSeconds[day, default: 0] += event.durationSeconds ?? 0
            }
        }

        if let (date, seconds) = dayFocusSeconds.max(by: { $0.value < $1.value }) {
            bestDayDate = date
            bestDaySeconds = seconds
        }

        let sortedDays = daySessionCounts.keys.sorted()
        var currentRun = 0
        var maxRun = 0
        var previousDay: Date?

        for day in sortedDays {
            let count = daySessionCounts[day] ?? 0
            if count >= 4 {
                if let prev = previousDay,
                   calendar.dateComponents([.day], from: prev, to: day).day == 1 {
                    currentRun += 1
                } else {
                    currentRun = 1
                }
                maxRun = max(maxRun, currentRun)
            } else {
                currentRun = 0
            }
            previousDay = day
        }

        bestStreak = maxRun

        let today = calendar.startOfDay(for: Date())
        currentStreak = 0
        for dayOffset in 0..<365 {
            guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { break }
            let count = daySessionCounts[day] ?? 0
            if count >= 4 {
                currentStreak += 1
            } else {
                break
            }
        }
    }

    private func formatDuration(_ seconds: Int) -> String {
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

}
