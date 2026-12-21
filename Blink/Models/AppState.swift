import Foundation
import SwiftUI
import Combine

/// Central observable state for the entire app
///
/// Usage: Access via `AppState.shared` singleton
/// All @Published properties trigger UI updates automatically
@MainActor
final class AppState: ObservableObject {

    // MARK: - Singleton

    static let shared = AppState()

    // MARK: - Timer State

    /// Current state of the timer state machine
    @Published var timerState: TimerState = .workRunning

    /// Seconds elapsed in current work session (0 to workDurationSeconds)
    @Published var workElapsedSeconds: Int = 0

    /// Seconds remaining in current break (breakDurationSeconds to 0)
    @Published var breakRemainingSeconds: Int = 0

    /// Seconds remaining in snooze period (snoozeDurationSeconds to 0)
    @Published var snoozeRemainingSeconds: Int = 0

    // MARK: - UI State

    /// Whether the break overlay windows should be visible
    @Published var isOverlayVisible: Bool = false

    /// Current phase within a gentle-mode break
    @Published var breakPhase: BreakPhase = .floating

    /// Seconds elapsed since break started (drives gentle-mode phase transitions)
    @Published var breakElapsedSeconds: Int = 0

    /// Whether the settings window is currently shown
    @Published var isSettingsVisible: Bool = false

    @Published var pauseUntil: Date?
    @Published var waitingForInput = false
    @Published var callContext: CallContext = .none

    // MARK: - Nudge State

    /// Whether a nudge panel is currently visible
    @Published var isNudgeVisible: Bool = false

    /// The type of nudge currently being shown (nil when not visible)
    @Published var activeNudgeType: NudgeType? = nil

    /// Whether nudges are paused for this session (until next break completes)
    @Published var nudgesPausedForSession: Bool = false

    // MARK: - Break Exercise State

    /// The exercise selected for the current break (nil when not on break or mode is not guided)
    @Published var activeBreakExercise: BreakExercise? = nil

    // MARK: - Call/Screen Share State

    /// Whether a break is being suppressed due to screen sharing
    @Published var breakDeferred: Bool = false

    /// Reason for break deferral (shown in menu bar)
    @Published var breakDeferralReason: String? = nil

    // MARK: - Dependencies

    /// Reference to settings for computing display values
    let settings = Settings.shared

    // MARK: - Computed Properties

    /// The time to display based on current state and display mode
    var displayTime: String {
        switch timerState {
        case .workRunning, .workPaused:
            // During work, show either elapsed or remaining based on settings
            let seconds: Int
            if settings.displayMode == .elapsed {
                seconds = workElapsedSeconds
            } else {
                seconds = max(0, settings.workDurationSeconds - workElapsedSeconds)
            }
            return formatTime(seconds)

        case .breakRunning:
            // During break, always show remaining time
            return formatTime(breakRemainingSeconds)

        case .snoozeRunning:
            // During snooze, show snooze remaining (overlay is hidden)
            return formatTime(snoozeRemainingSeconds)
        }
    }

    /// Full menu bar title including pause indicator
    var menuBarTitle: String {
        if breakDeferred && timerState != .workPaused {
            return "⏳ \(displayTime)"
        }
        switch timerState {
        case .workPaused:
            return "⏸ \(displayTime)"
        case .snoozeRunning: return "☾ \(displayTime)"
        case .breakRunning: return "◷ \(displayTime)"
        default:
            return displayTime
        }
    }

    /// Progress through current work session (0.0 to 1.0)
    var workProgress: Double {
        guard settings.workDurationSeconds > 0 else { return 0 }
        return Double(workElapsedSeconds) / Double(settings.workDurationSeconds)
    }

    // MARK: - Initialization

    private init() {
        // Private to enforce singleton pattern
    }

    // MARK: - Helpers

    /// Format seconds as "mm:ss" string
    private func formatTime(_ totalSeconds: Int) -> String {
        TimeFormatting.formatTime(totalSeconds)
    }

    // MARK: - Reset

    /// Reset all state to initial values (useful for testing)
    func reset() {
        timerState = .workRunning
        workElapsedSeconds = 0
        breakRemainingSeconds = 0
        snoozeRemainingSeconds = 0
        isOverlayVisible = false
        breakPhase = .floating
        breakElapsedSeconds = 0
        isSettingsVisible = false
        pauseUntil = nil
        waitingForInput = false
        callContext = .none
        isNudgeVisible = false
        activeNudgeType = nil
        nudgesPausedForSession = false
        activeBreakExercise = nil
        breakDeferred = false
        breakDeferralReason = nil
    }
}
