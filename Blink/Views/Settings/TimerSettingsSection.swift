import SwiftUI

/// The editable pair is local to the window. Only Save writes preferences.
struct RhythmDraft: Equatable {
    var work: String
    var rest: String

    init(work: Int, rest: Int) {
        self.work = String(work)
        self.rest = String(rest)
    }

    var workMinutes: Int? { Int(work).flatMap { (1...90).contains($0) ? $0 : nil } }
    var restMinutes: Int? { Int(rest).flatMap { (1...30).contains($0) ? $0 : nil } }
    var isValid: Bool { workMinutes != nil && restMinutes != nil }
    var preset: TimerPreset {
        TimerPreset.matching(work: workMinutes ?? 0, breakMins: restMinutes ?? 0)
    }

    @MainActor @discardableResult
    func save(to settings: Settings) -> Bool {
        guard let workMinutes, let restMinutes else { return false }
        settings.workDurationMinutes = workMinutes
        settings.breakDurationMinutes = restMinutes
        settings.timerPreset = preset
        settings.objectWillChange.send()
        return true
    }
}

struct TimerSettingsSection: View {
    @ObservedObject var settings: Settings
    @State private var draft: RhythmDraft
    private var saved: RhythmDraft {
        RhythmDraft(work: settings.workDurationMinutes, rest: settings.breakDurationMinutes)
    }
    @ObservedObject private var state = AppState.shared

    init(settings: Settings) {
        self.settings = settings
        let current = RhythmDraft(work: settings.workDurationMinutes, rest: settings.breakDurationMinutes)
        _draft = State(initialValue: current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Timer").font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("Rhythm").font(.headline)
                    Spacer()
                    Text(draft.preset.displayName).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    ForEach(TimerPreset.allCases.filter { $0 != .custom }) { preset in
                        presetButton(preset)
                    }
                }
                HStack(spacing: 20) {
                    duration("Work", text: $draft.work, valid: draft.workMinutes != nil, max: 90)
                    duration("Break", text: $draft.rest, valid: draft.restMinutes != nil, max: 30)
                }
                Divider()
                HStack {
                    Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if draft != saved { Button("Cancel") { draft = saved } }
                    Button("Save") {
                        if draft.save(to: settings) {
                            draft = saved
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!draft.isValid || draft == saved)
                }
            }
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
            Toggle(isOn: $settings.soundEnabled) {
                Text("Play a sound when a break starts").frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle(isOn: $settings.lockScreenAfterBreak) {
                Text("Lock screen after a break").frame(maxWidth: .infinity, alignment: .leading)
                Text("Only after \(settings.idleIgnoreThreshold) seconds without input.")
            }
        }
        .toggleStyle(.switch)
        .onChange(of: saved) { previous, current in
            // A synced change updates an untouched form. Cancel always uses
            // the latest settings, without overwriting a draft mid-edit.
            if draft == previous { draft = current }
        }
    }

    private var note: String {
        if !draft.isValid { return "Check both durations." }
        if draft == saved { return "Your current rhythm" }
        if let minutes = draft.workMinutes, minutes * 60 <= state.workElapsedSeconds,
           state.timerState == .workRunning || state.timerState == .workPaused {
            return "Saving makes a break due when you work."
        }
        return "Save applies both times now."
    }

    private func duration(_ name: String, text: Binding<String>, valid: Bool, max: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).fontWeight(.medium)
            HStack(spacing: 6) {
                TextField(name, text: text)
                    .labelsHidden().multilineTextAlignment(.trailing)
                    .font(.title3.monospacedDigit()).frame(width: 68)
                Stepper(name, value: Binding(get: { Int(text.wrappedValue) ?? 1 },
                                             set: { text.wrappedValue = String($0) }), in: 1...max)
                    .labelsHidden()
                Text("minutes").foregroundStyle(.secondary)
            }
            if !valid { Text("Enter 1–\(max) minutes").font(.caption).foregroundStyle(.red) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func presetButton(_ preset: TimerPreset) -> some View {
        let selected = draft.preset == preset
        return Button {
            draft = RhythmDraft(work: preset.workMinutes, rest: preset.breakMinutes)
        } label: {
            VStack(spacing: 4) {
                Text(preset.displayName).font(.system(size: 12, weight: .medium))
                Text("\(preset.workMinutes) / \(preset.breakMinutes)").monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.displayName), \(preset.workMinutes) minutes work, \(preset.breakMinutes) minutes break")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
