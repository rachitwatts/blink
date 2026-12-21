#if os(macOS)
import SwiftUI
import Combine

// Only the status item needs the live countdown. Observing it in BlinkApp
// also invalidates the menu scene and can close a highlighted submenu.
struct MenuBarClock: View {
    @ObservedObject private var state = AppState.shared

    var body: some View {
        Text(state.menuBarTitle).monospacedDigit()
            .accessibilityLabel(MenuBarView.status(state))
    }
}

struct MenuBarView: View {
    private let state = AppState.shared
    private let engine = TimerEngine.shared
    @ObservedObject private var settings = Settings.shared
    @State private var today: TodayStats?
    @State private var menu = MenuBarSnapshot(AppState.shared)

    static func status(_ state: AppState) -> String {
        if state.timerState == .workPaused {
            if let end = state.pauseUntil {
                let prefix = Calendar.current.isDateInToday(end) ? "" : "tomorrow "
                return "Paused until " + prefix + end.formatted(date: .omitted, time: .shortened)
            }
            return "Paused until you resume"
        }
        if state.breakDeferred { return "Break waiting · " + (state.breakDeferralReason ?? "Waiting") }
        switch state.timerState {
        case .workRunning, .workPaused:
            if let reason = state.callContext.reason { return reason + " · Automatic breaks on hold" }
            if state.waitingForInput { return "Waiting for activity · Clock stopped" }
            let seconds = max(0, state.settings.workDurationSeconds - state.workElapsedSeconds)
            return "Next break in " + TimeFormatting.formatTime(seconds) + " · " + state.settings.breakStyle.displayName
        case .snoozeRunning:
            let end = Date().addingTimeInterval(Double(state.snoozeRemainingSeconds))
            return state.callContext.reason.map { "Snoozed · " + $0 } ??
                "Snoozed until " + end.formatted(date: .omitted, time: .shortened)
        case .breakRunning:
            return "Break · " + state.displayTime + " left"
        }
    }

    var body: some View {
        Text(menu.heading)
            .onAppear { menu = MenuBarSnapshot(state) }
            .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { note in
                guard let root = note.object as? NSMenu, root.supermenu == nil else { return }
                menu = MenuBarSnapshot(state)
            }
            .onReceive(state.objectWillChange.receive(on: DispatchQueue.main)) { _ in
                if menu.actionsChanged(state) {
                    menu = MenuBarSnapshot(state)
                }
            }
        Divider()
        switch menu.timerState {
        case .workRunning, .workPaused:
            Button(menu.timerState == .workPaused ? "Resume now" : "Pause") { engine.togglePause() }
                .keyboardShortcut("p")
            Menu("Pause until") {
                ForEach([15, 30, 60], id: \.self) { minutes in
                    let end = menu.openedAt.addingTimeInterval(Double(minutes * 60))
                    Button("\(end.formatted(date: .omitted, time: .shortened)) · \(minutes) min") {
                        engine.pause(for: .seconds(minutes * 60))
                    }
                }
                Button("Choose a time…") { PausePicker.present() }
                if menu.pauseUntil != nil {
                    Button("Until I resume") { engine.pauseIndefinitely() }
                }
            }
            Button(settings.breakStyle == .notificationOnly ? "Send break reminder" : "Start full-screen break now") {
                engine.startBreakNow()
            }
            Divider()
            Button("Restart work timer") { engine.restartSession() }.keyboardShortcut("r")
        case .breakRunning, .snoozeRunning:
            if menu.timerState == .snoozeRunning {
                Button("Restart break now") { engine.startBreakNow() }
            } else if menu.breakDeferred {
                Button("Take break now") { engine.startBreakNow() }
            } else {
                Button("Snooze \(settings.snoozeDurationMinutes) min") { engine.snoozeBreak() }
            }
            Button("Skip this break") { engine.skipBreak() }
        }
        Divider()
        if let today {
            Text("Today · \(today.focusTimeFormatted) focus · \(today.breaksCompleted) finished · \(today.breaksSkipped) skipped")
        }
        Button("Dashboard…") { DashboardWindowController.shared.showDashboard() }.keyboardShortcut("d")
        Button("Settings…") { SettingsWindowController.shared.showSettings() }.keyboardShortcut(",")
        Divider()
        Toggle("Launch at Login", isOn: $settings.launchAtLogin)
            .onChange(of: settings.launchAtLogin) { _, value in LaunchAtLoginManager.shared.setEnabled(value) }
        Button("Check for Updates…") { UpdaterService.shared.checkForUpdates() }
        Divider()
        Button("Quit Blink") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
            .onAppear { today = TodayStats(events: AnalyticsService.shared.eventsForToday()) }
    }
}

/// Keep the rows stable while the user navigates, unless the available actions change.
@MainActor
struct MenuBarSnapshot {
    let openedAt = Date()
    let heading: String
    let timerState: TimerState
    let pauseUntil: Date?
    let breakDeferred: Bool
    let reason: String?

    init(_ state: AppState) {
        heading = MenuBarView.status(state)
        timerState = state.timerState
        pauseUntil = state.pauseUntil
        breakDeferred = state.breakDeferred
        reason = state.breakDeferralReason ?? state.callContext.reason
    }

    func actionsChanged(_ state: AppState) -> Bool {
        timerState != state.timerState || pauseUntil != state.pauseUntil || breakDeferred != state.breakDeferred
            || reason != (state.breakDeferralReason ?? state.callContext.reason)
    }
}

private struct PausePicker: View {
    @MainActor private static var window: NSWindow?
    @State private var time = Date().addingTimeInterval(1800)

    static func present() {
        if window == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: PausePicker()))
            panel.title = "Pause Blink"
            panel.styleMask = [.titled, .closable]
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        } else {
            window?.contentViewController = NSHostingController(rootView: PausePicker())
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DatePicker("Resume at", selection: $time, displayedComponents: .hourAndMinute)
            Text(TimerEngine.nextPauseEnd(time, after: Date()), format: .dateTime.weekday(.wide).hour().minute())
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { Self.window?.close() }.keyboardShortcut(.cancelAction)
                Button("Pause") {
                    TimerEngine.shared.pause(until: time)
                    Self.window?.close()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 300)
    }
}
#endif
