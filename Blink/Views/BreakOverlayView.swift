import SwiftUI

#if os(visionOS)
extension Notification.Name {
    static let breakOverlayEscPressed = Notification.Name("breakOverlayEscPressed")
}
#endif

/// Full-screen break overlay content
///
/// Shows countdown timer, calming message, and snooze/skip buttons.
/// Uses a dark gradient background with soft purple glow.
/// Observes `AppState.breakRemainingSeconds` for the countdown display.
struct BreakOverlayView: View {

    // MARK: - State

    /// Shared app state - provides breakRemainingSeconds for countdown display
    @ObservedObject private var appState = AppState.shared

    var body: some View {
        GeometryReader { geometry in
            let short = geometry.size.height < 760
            VStack(spacing: short ? 12 : 22) {
                Spacer(minLength: 0)
                countdownTimerView
                Spacer(minLength: 0)
                breakContent(short: short)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
                buttonRow
                hintText
            }
            .padding(.horizontal, 20)
            .padding(.vertical, short ? 20 : 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(backgroundGradient)
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        ZStack {
            // Base dark gradient
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.05, blue: 0.12),
                    Color(red: 0.08, green: 0.06, blue: 0.15),
                    Color(red: 0.05, green: 0.05, blue: 0.12),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft purple glow in center
            RadialGradient(
                colors: [
                    Color.purple.opacity(0.15),
                    Color.clear,
                ],
                center: .center,
                startRadius: 100,
                endRadius: 500
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Timer Display

    private var countdownTimerView: some View {
        Text(formatTime(appState.breakRemainingSeconds))
            .font(.system(size: 80, weight: .light, design: .monospaced))
            .foregroundColor(.white)
            .accessibilityLabel(
                "Time remaining: \(formatTimeAccessible(appState.breakRemainingSeconds))")
    }

    // MARK: - Break Content

    @ViewBuilder
    private func breakContent(short: Bool) -> some View {
        switch Settings.shared.breakContentMode {
        case .guided:
            if let exercise = appState.activeBreakExercise {
                BreakExerciseView(exercise: exercise, short: short)
            }
        case .staticMessage:
            Text("Look away. Blink. Breathe.")
                .font(.system(size: 24, weight: .regular))
                .foregroundColor(.white.opacity(0.7))
        case .none:
            EmptyView()
        }
    }

    // MARK: - Buttons

    /// Fixed width for both buttons to ensure visual symmetry
    private let buttonWidth: CGFloat = 140

    private var buttonRow: some View {
        HStack(spacing: 20) {
            // Snooze button
            Button(action: {
                performSnooze()
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Snooze \(Settings.shared.snoozeDurationMinutes) min")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(width: buttonWidth)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.15))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Snooze for \(Settings.shared.snoozeDurationMinutes) minutes")
            .accessibilityHint("Postpones this break")

            // Skip button
            Button(action: {
                performSkip()
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14, weight: .medium))
                    Text("Skip")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundColor(.white.opacity(0.8))
                .frame(width: buttonWidth)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip break")
            .accessibilityHint("Ends break immediately and starts new work session")
        }
    }

    // MARK: - Hints

    private var hintText: some View {
        Text("Esc to snooze  •  Esc twice to skip")
            .font(.system(size: 13))
            .foregroundColor(.white.opacity(0.8))
    }

    // MARK: - Actions

    /// Snooze the break
    private func performSnooze() {
        TimerEngine.shared.snoozeBreak()
    }

    /// Skip the break
    private func performSkip() {
        TimerEngine.shared.skipBreak()
    }

    private func formatTime(_ totalSeconds: Int) -> String {
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Format seconds for accessibility (spoken)
    private func formatTimeAccessible(_ totalSeconds: Int) -> String {
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes > 0 {
            return "\(minutes) minutes and \(seconds) seconds"
        } else {
            return "\(seconds) seconds"
        }
    }
}

// MARK: - Preview

#Preview {
    BreakOverlayView()
        .frame(width: 800, height: 600)
}
