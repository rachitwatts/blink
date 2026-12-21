import SwiftUI

struct MonthView: View {
    @State private var events: [SessionEvent] = []
    @State private var now = Date()
    @ObservedObject private var service = AnalyticsService.shared

    private var period: HistoryPeriod {
        HistoryPeriod(endingBefore: Calendar.current.date(byAdding: .day, value: 1, to: now)!, days: 30)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Last 30 days · Including today").font(.callout).foregroundStyle(.secondary)
                WeekReport(period: period, events: events)
            }.padding(20)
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
