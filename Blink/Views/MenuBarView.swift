#if os(macOS)
import SwiftUI

struct MenuBarView: View {
    @ObservedObject private var state = AppState.shared
    private let engine = TimerEngine.shared
    @ObservedObject private var settings = Settings.shared
    @State private var today: TodayStats?

    static func status(_ state: AppState) -> String {
        if state.timerState == .workPaused {
            if let end = state.pauseUntil {
                let prefix = Calendar.current.isDateInToday(end) ? "" : "tomorrow "
                return "Paused until " + prefix + end.formatted(date: .omitted, time: .shortened)
            }
            return "Paused until you resume"
        }
        if state.breakDeferred { return "Break on hold · " + (state.breakDeferralReason ?? "Waiting") }
        switch state.timerState {
        case .workRunning, .workPaused:
            if state.sharingScreen { return "Screen sharing · Automatic breaks on hold" }
            if state.waitingForInput { return "Waiting for activity · Clock stopped" }
            let seconds = max(0, state.settings.workDurationSeconds - state.workElapsedSeconds)
            return "Next break in " + TimeFormatting.formatTime(seconds) + " · " + state.settings.breakStyle.displayName
        case .snoozeRunning:
            let end = Date().addingTimeInterval(Double(state.snoozeRemainingSeconds))
            return state.sharingScreen ? "Snoozed · Waiting for screen sharing to end" :
                "Snoozed until " + end.formatted(date: .omitted, time: .shortened)
        case .breakRunning:
            return "Break · " + state.displayTime + " left"
        }
    }

    var body: some View {
        Text(Self.status(state))
        Divider()
        switch state.timerState {
        case .workRunning, .workPaused:
            Button(state.timerState == .workPaused ? "Resume now" : "Pause") { engine.togglePause() }
                .keyboardShortcut("p")
            Menu("Pause until") {
                ForEach([15, 30, 60], id: \.self) { minutes in
                    let end = Date().addingTimeInterval(Double(minutes * 60))
                    Button("\(end.formatted(date: .omitted, time: .shortened)) · \(minutes) min") {
                        engine.pause(for: .seconds(minutes * 60))
                    }
                }
                Button("Choose a time…") { PausePicker.present() }
                if state.pauseUntil != nil {
                    Button("Until I resume") { engine.pauseIndefinitely() }
                }
            }
            Button(settings.breakStyle == .notificationOnly ? "Send break reminder" : "Start full-screen break now") {
                engine.startBreakNow()
            }
            Divider()
            Button("Restart work timer") { engine.restartSession() }.keyboardShortcut("r")
        case .breakRunning, .snoozeRunning:
            if state.timerState == .snoozeRunning {
                Button("Restart break now") { engine.startBreakNow() }
            } else if state.breakDeferred {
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
