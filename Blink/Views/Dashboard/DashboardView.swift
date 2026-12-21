import SwiftUI

/// Available tabs in the analytics dashboard
enum DashboardTab: String, CaseIterable {
    case today = "Today"
    case week = "Week"
    case month = "Month"
    case allTime = "All Time"
}

/// Main dashboard container with tab bar
///
/// Provides navigation between Today, Week, Month, and All Time views.
struct DashboardView: View {
    @State private var selectedTab: DashboardTab

    @State private var weekEndingBefore: Date?

    init(initialTab: DashboardTab = .today, weekEndingBefore: Date? = nil) {
        _weekEndingBefore = State(initialValue: weekEndingBefore)
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Tab bar
            HStack(spacing: 0) {
                ForEach(DashboardTab.allCases, id: \.self) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .regular))
                            .foregroundColor(selectedTab == tab ? .primary : .secondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                selectedTab == tab
                                    ? Color.platformControlBackground
                                    : Color.clear
                            )
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.platformWindowBackground)

            Divider()

            // Content
            switch selectedTab {
            case .today:
                TodayView()
            case .week:
                if let end = weekEndingBefore, !Calendar.current.isDateInToday(end) {
                    Button("Show latest week") { weekEndingBefore = nil }.padding(.top, 10)
                }
                WeekView(endingBefore: weekEndingBefore).id(weekEndingBefore)
            case .month:
                MonthView()
            case .allTime:
                AllTimeView()
            }
        }
    }
}

/// Placeholder for tabs not yet implemented
struct PlaceholderTabView: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)
            Text(message)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
