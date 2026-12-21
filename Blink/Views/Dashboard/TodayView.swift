import SwiftUI

struct TodayView: View {
    @State private var events: [SessionEvent] = []
    @ObservedObject private var service = AnalyticsService.shared

    var body: some View {
        let stats = TodayStats(events: events)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(Date(), format: .dateTime.weekday(.wide).month().day())
                    .font(.title2.weight(.semibold))
                HistorySummary(stats: stats)
                if stats.hasRecords {
                    let timeline = TodayStats.timelineSegments(from: events)
                    if !timeline.isEmpty {
                        Text("Recorded time").font(.headline)
                        TimelineView(segments: timeline, dayStart: Calendar.current.startOfDay(for: Date()), dayEnd: Date())
                    }
                    SessionLogView(entries: TodayStats.sessionLogEntries(from: events))
                } else {
                    Text("No records yet today. Work appears when a session ends.").foregroundStyle(.secondary)
                }
            }.padding(20)
        }
        .onAppear { reload() }
        .onChange(of: service.revision) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in reload() }
    }

    private func reload() { events = service.eventsForToday() }
}
