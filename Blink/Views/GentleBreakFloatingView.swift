import SwiftUI

struct GentleBreakFloatingView: View {
    @ObservedObject private var state = AppState.shared
    private let settings = Settings.shared

    var body: some View {
        VStack(spacing: 0) {
            Text(TimeFormatting.formatTime(state.breakRemainingSeconds))
                .font(.system(size: 48, weight: .light, design: .monospaced))
                .accessibilityLabel("\(state.breakRemainingSeconds) seconds left in break")
            Text("Full screen in \(max(0, TimerEngine.gentleFullscreenThreshold - state.breakElapsedSeconds)) seconds")
                .font(.system(size: 14, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.86))
            Spacer(minLength: 4)
            switch settings.breakContentMode {
            case .guided:
                if let exercise = state.activeBreakExercise {
                    BreakExerciseView(exercise: exercise, compact: true)
                }
            case .staticMessage:
                Text("Look away. Blink. Breathe.")
            case .none:
                EmptyView()
            }
            Spacer(minLength: 6)
            HStack(spacing: 10) {
                action("Snooze \(settings.snoozeDurationMinutes) min", icon: "moon.zzz", prominent: true) {
                    TimerEngine.shared.snoozeBreak()
                }
                action("Skip", icon: "forward.fill", prominent: false) { TimerEngine.shared.skipBreak() }
            }
            Text("Keep typing or use Blink in the menu bar")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                .padding(.top, 9)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.16),
                                            Color(red: 0.05, green: 0.05, blue: 0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func action(_ title: String, icon: String, prominent: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(.white.opacity(prominent ? 0.19 : 0.11), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
