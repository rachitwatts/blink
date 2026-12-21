import XCTest
@testable import Blink

final class TimerPresetTests: BlinkTestCase {

    // MARK: - Preset Values

    func testClassicPreset() {
        let preset = TimerPreset.classic
        XCTAssertEqual(preset.workMinutes, 20)
        XCTAssertEqual(preset.breakMinutes, 5)
        // Assert the durations (the contract), not the display copy — coupling
        // to the exact name string is what broke this test in #46.
        XCTAssertFalse(preset.displayName.isEmpty)
    }

    func testPomodoroPreset() {
        let preset = TimerPreset.pomodoro
        XCTAssertEqual(preset.workMinutes, 25)
        XCTAssertEqual(preset.breakMinutes, 5)
        XCTAssertFalse(preset.displayName.isEmpty)
    }

    func testDeskTimePreset() {
        let preset = TimerPreset.deskTime
        XCTAssertEqual(preset.workMinutes, 52)
        XCTAssertEqual(preset.breakMinutes, 17)
        XCTAssertFalse(preset.displayName.isEmpty)
    }

    func testUltradianPreset() {
        let preset = TimerPreset.ultradian
        XCTAssertEqual(preset.workMinutes, 90)
        XCTAssertEqual(preset.breakMinutes, 20)
        XCTAssertFalse(preset.displayName.isEmpty)
    }

    // MARK: - Matching

    func testMatchingFindsPomodoro() {
        XCTAssertEqual(TimerPreset.matching(work: 25, breakMins: 5), .pomodoro)
    }

    func testMatchingFindsDeskTime() {
        XCTAssertEqual(TimerPreset.matching(work: 52, breakMins: 17), .deskTime)
    }

    func testMatchingReturnsCustomForUnknown() {
        XCTAssertEqual(TimerPreset.matching(work: 33, breakMins: 7), .custom)
    }

    func testMatchingPartialMatchIsCustom() {
        // Work matches pomodoro but break doesn't
        XCTAssertEqual(TimerPreset.matching(work: 25, breakMins: 10), .custom)
    }

    // MARK: - Settings Integration

    func testDefaultPresetIsPomodoro() {
        XCTAssertEqual(Settings.shared.timerPreset, .pomodoro)
    }

    func testPresetRoundTrip() {
        Settings.shared.timerPreset = .ultradian
        XCTAssertEqual(Settings.shared.timerPreset, .ultradian)
    }

    func testResetRestoresDefaultPreset() {
        Settings.shared.timerPreset = .deskTime
        Settings.shared.resetToDefaults()
        XCTAssertEqual(Settings.shared.timerPreset, .pomodoro)
    }
}

final class RhythmCommitTests: BlinkTestCase {
    func testOnlyAValidPairChangesTheSavedRhythm() {
        let settings = Settings.shared
        var draft = RhythmDraft(work: 38, rest: 6)
        AppState.shared.workElapsedSeconds = 920
        draft.rest = ""
        XCTAssertFalse(draft.save(to: settings))
        draft.rest = "31"
        XCTAssertFalse(draft.save(to: settings))
        draft.rest = "6"
        XCTAssertEqual(settings.workDurationMinutes, 25)
        XCTAssertEqual(settings.breakDurationMinutes, 5)
        XCTAssertTrue(draft.save(to: settings))
        XCTAssertEqual(settings.workDurationMinutes, 38)
        XCTAssertEqual(settings.breakDurationMinutes, 6)
        XCTAssertEqual(settings.timerPreset, .custom)
        XCTAssertEqual(testDefaults.integer(forKey: "workDurationMinutes"), 38)
        XCTAssertEqual(testDefaults.integer(forKey: "breakDurationMinutes"), 6)
        XCTAssertEqual(AppState.shared.workElapsedSeconds, 920)
        XCTAssertTrue(RhythmDraft(work: 25, rest: 5).save(to: settings))
        XCTAssertEqual(settings.timerPreset, .pomodoro)
    }

    func testChangingWorkLengthOnlyAffectsDueCheckAfterCommit() {
        let draft = RhythmDraft(work: 15, rest: 3)
        AppState.shared.workElapsedSeconds = 1080
        TimerEngine.shared.tick()
        XCTAssertEqual(AppState.shared.timerState, .workRunning)
        XCTAssertTrue(draft.save(to: .shared))
        TimerEngine.shared.tick()
        XCTAssertEqual(AppState.shared.timerState, .breakRunning)
        XCTAssertEqual(AppState.shared.breakRemainingSeconds, 180)
    }
}
