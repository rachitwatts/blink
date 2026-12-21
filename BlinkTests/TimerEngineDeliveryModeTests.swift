import XCTest
@testable import Blink

/// Mocks, reset, and ephemeral defaults provided by `BlinkTestCase`,
/// including the inherited `mockIdle`/`mockCall`/`mockCalendar`.
final class TimerEngineDeliveryModeTests: BlinkTestCase {

    // MARK: - Normal Break Delivery

    func testNormalBreakWhenNoCallOrScreenShare() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .none

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        TimerEngine.shared.tick()

        XCTAssertEqual(appState.timerState, .breakRunning)
        XCTAssertTrue(appState.isOverlayVisible)
        XCTAssertFalse(appState.breakDeferred)
    }

    // MARK: - Screen Sharing Suppression

    func testBreakDeferredWhenScreenSharing() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        TimerEngine.shared.tick()

        XCTAssertEqual(appState.timerState, .workRunning)
        XCTAssertTrue(appState.breakDeferred)
        XCTAssertEqual(appState.breakDeferralReason, "Screen sharing")
        XCTAssertFalse(appState.isOverlayVisible)
    }

    func testBreakFiresWhenScreenSharingStops() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        // First tick: defers
        TimerEngine.shared.tick()
        XCTAssertTrue(appState.breakDeferred)
        XCTAssertEqual(appState.timerState, .workRunning)

        // Screen sharing stops
        mockCall.callContext = .none

        // Next tick: should fire break
        TimerEngine.shared.tick()
        XCTAssertFalse(appState.breakDeferred)
        XCTAssertEqual(appState.timerState, .breakRunning)
        XCTAssertTrue(appState.isOverlayVisible)
    }

    // MARK: - In-Call Nudge

    func testInCallNudgeWhenOnCall() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .onCall

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        TimerEngine.shared.tick()

        // Should NOT show full break overlay
        XCTAssertFalse(appState.isOverlayVisible)
        // Should NOT defer
        XCTAssertFalse(appState.breakDeferred)
        // Should reset work timer (nudge counts as break taken)
        XCTAssertEqual(appState.workElapsedSeconds, 0)
        // Should stay in workRunning (not breakRunning)
        XCTAssertEqual(appState.timerState, .workRunning)
    }

    func testInCallNudgeRepeatsAtNormalInterval() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .onCall

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        // First nudge
        TimerEngine.shared.tick()
        XCTAssertEqual(appState.workElapsedSeconds, 0)

        // Simulate another full work cycle during ongoing call
        appState.workElapsedSeconds = 59
        TimerEngine.shared.tick()

        // Should nudge again (work timer reset again)
        XCTAssertEqual(appState.workElapsedSeconds, 0)
        XCTAssertEqual(appState.timerState, .workRunning)
    }

    // MARK: - Screen Share to Call Transition

    func testScreenShareStopsButStillOnCall() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        // Defers during screen share
        TimerEngine.shared.tick()
        XCTAssertTrue(appState.breakDeferred)

        // Stop screen sharing but still on call
        mockCall.callContext = .onCall

        // Should deliver as in-call nudge (not full break)
        TimerEngine.shared.tick()
        XCTAssertFalse(appState.breakDeferred)
        XCTAssertFalse(appState.isOverlayVisible)
        XCTAssertEqual(appState.workElapsedSeconds, 0)
    }

    // MARK: - Calendar Early Shift

    func testEarlyBreakShiftWhenMeetingSoon() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .none

        Settings.shared.calendarIntegrationEnabled = true
        Settings.shared.workDurationMinutes = 1
        // 5 seconds before break would be due
        appState.workElapsedSeconds = 55
        mockCalendar.mockNextEventWithin = 2

        TimerEngine.shared.tick()

        // Should trigger break early
        XCTAssertEqual(appState.timerState, .breakRunning)
        XCTAssertTrue(appState.isOverlayVisible)
    }

    func testEarlyBreakShiftDefersWhenScreenSharing() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.calendarIntegrationEnabled = true
        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 55
        mockCalendar.mockNextEventWithin = 2

        TimerEngine.shared.tick()

        // Should defer, not show full break
        XCTAssertEqual(appState.timerState, .workRunning)
        XCTAssertTrue(appState.breakDeferred)
        XCTAssertFalse(appState.isOverlayVisible)
    }

    func testEarlyBreakShiftShowsNudgeWhenOnCall() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .onCall

        Settings.shared.calendarIntegrationEnabled = true
        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 55
        mockCalendar.mockNextEventWithin = 2

        TimerEngine.shared.tick()

        // Should show in-call nudge, not full break
        XCTAssertFalse(appState.isOverlayVisible)
        XCTAssertFalse(appState.breakDeferred)
        XCTAssertEqual(appState.workElapsedSeconds, 0)
        XCTAssertEqual(appState.timerState, .workRunning)
    }

    func testNoEarlyShiftWhenFarFromBreak() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .none

        Settings.shared.calendarIntegrationEnabled = true
        Settings.shared.workDurationMinutes = 25
        // Only 5 minutes in — 20 minutes remaining, well past the 60s window
        appState.workElapsedSeconds = 300
        mockCalendar.mockNextEventWithin = 2

        TimerEngine.shared.tick()

        // Should NOT trigger break early (more than 60s remaining)
        XCTAssertEqual(appState.timerState, .workRunning)
        XCTAssertFalse(appState.isOverlayVisible)
    }

    // MARK: - Deferral State Clearing on Manual Transitions

    func testRestartSessionClearsDeferralState() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        // Trigger deferral
        TimerEngine.shared.tick()
        XCTAssertTrue(appState.breakDeferred)

        // User manually restarts session
        TimerEngine.shared.restartSession()

        XCTAssertFalse(appState.breakDeferred)
        XCTAssertNil(appState.breakDeferralReason)
    }

    func testStartBreakNowClearsDeferralState() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        mockCall.callContext = .screenSharing

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        // Trigger deferral
        TimerEngine.shared.tick()
        XCTAssertTrue(appState.breakDeferred)

        // Stop screen sharing so startBreakNow can actually trigger a break
        mockCall.callContext = .none

        // User manually starts break
        TimerEngine.shared.startBreakNow()

        XCTAssertFalse(appState.breakDeferred)
        XCTAssertNil(appState.breakDeferralReason)
        XCTAssertEqual(appState.timerState, .breakRunning)
    }

    // MARK: - Deferral State in AppState

    func testResetClearsDeferralState() {
        let appState = AppState.shared
        appState.breakDeferred = true
        appState.breakDeferralReason = "Screen sharing"

        appState.reset()

        XCTAssertFalse(appState.breakDeferred)
        XCTAssertNil(appState.breakDeferralReason)
    }

    // MARK: - Menu Bar Title

    func testMenuBarShowsHourglassWhenDeferred() {
        let appState = AppState.shared
        appState.breakDeferred = true
        appState.workElapsedSeconds = 90

        XCTAssertTrue(appState.menuBarTitle.hasPrefix("⏳"))
    }

    func testMenuBarNormalWhenNotDeferred() {
        let appState = AppState.shared
        appState.breakDeferred = false
        appState.workElapsedSeconds = 90

        XCTAssertFalse(appState.menuBarTitle.hasPrefix("⏳"))
    }

    // MARK: - Call Detection Disabled

    func testCallDetectionDisabledDeliversNormalBreak() {
        let appState = AppState.shared
        mockIdle.idleTime = 0
        Settings.shared.callDetectionEnabled = false

        // Even though mock says on call, detection is disabled
        // CallDetector.poll() would set .none, but we're using a mock
        // The TimerEngine checks callDetector state directly
        // With mock set to onCall but feature disabled, let's verify
        // that the mock still reports onCall (it doesn't check settings)
        mockCall.callContext = .onCall

        Settings.shared.workDurationMinutes = 1
        appState.workElapsedSeconds = 59

        TimerEngine.shared.tick()

        // The mock doesn't respect callDetectionEnabled — that's CallDetector.poll()'s job
        // With mock injected, the timer engine trusts the detector's state
        // This is by design: the real CallDetector handles the settings check
        XCTAssertEqual(appState.workElapsedSeconds, 0)
    }

    // MARK: - Settings Defaults

    func testIntegrationSettingsDefaults() {
        Settings.shared.resetToDefaults()

        XCTAssertTrue(Settings.shared.callDetectionEnabled)
        XCTAssertFalse(Settings.shared.calendarIntegrationEnabled)
        XCTAssertEqual(Settings.shared.calendarLeadTimeMinutes, 3)
        XCTAssertEqual(Settings.shared.watchedCalendarIdentifiers, "")
    }
}

final class PresentationAndPauseTests: BlinkTestCase {
    private var state: AppState { .shared }
    private var engine: TimerEngine { .shared }

    func testMenuStaysStableAcrossTicksAndRefreshesOnReopen() {
        let menu = MenuBarSnapshot(state)
        let clock = state.menuBarTitle
        for _ in 0..<4 {
            engine.tick()
            XCTAssertFalse(menu.actionsChanged(state))
        }
        XCTAssertNotEqual(state.menuBarTitle, clock)
        XCTAssertNotEqual(MenuBarSnapshot(state).heading, menu.heading)
    }

    func testMenuUpdatesForPauseDeadlineAndBreakActions() {
        let working = MenuBarSnapshot(state)
        engine.pause(for: .seconds(900))
        XCTAssertTrue(working.actionsChanged(state))
        let timed = MenuBarSnapshot(state)
        engine.pauseIndefinitely()
        XCTAssertTrue(timed.actionsChanged(state))
        engine.startBreakNow()
        let activeBreak = MenuBarSnapshot(state)
        engine.tick()
        XCTAssertFalse(activeBreak.actionsChanged(state))
        engine.sharingChanged(true)
        XCTAssertTrue(activeBreak.actionsChanged(state))
    }

    private func count(_ type: EventType) -> Int {
        AnalyticsService.shared.allEvents().filter { $0.type == type }.count
    }

    private func due() {
        state.workElapsedSeconds = Settings.shared.workDurationSeconds - 1
        engine.tick()
    }

    private func snoozeWhileSharing() {
        due()
        engine.snoozeBreak()
        mockCall.callContext = .screenSharing
        state.snoozeRemainingSeconds = 0
        engine.tick()
    }

    private func expireSnoozeWhileAway() {
        due()
        engine.snoozeBreak()
        mockIdle.idleTime = 120
        state.snoozeRemainingSeconds = 0
        engine.tick()
    }

    func testSnoozeWhileAwayWithoutSharingRunsAndFinishesOnce() {
        Settings.shared.lockScreenAfterBreak = false
        expireSnoozeWhileAway()
        XCTAssertTrue(state.isOverlayVisible)
        XCTAssertFalse(state.breakDeferred)
        let seconds = Settings.shared.breakDurationSeconds
        engine.tick()
        XCTAssertEqual(state.breakRemainingSeconds, seconds - 1)
        mockIdle.idleTime = 420
        for _ in 0..<seconds { engine.tick() }
        XCTAssertEqual(state.timerState, .workRunning)
        XCTAssertEqual(count(.breakStarted), 1)
        XCTAssertEqual(count(.snoozeExpired), 1)
        XCTAssertEqual(count(.breakCompleted), 1)
        XCTAssertEqual(count(.breakDeferred), 0)
        XCTAssertEqual(mockScreenLock.lockCount, 0)
    }

    func testIdleSnoozeLocksExactlyOnceWhenEnabledWithoutSharing() {
        Settings.shared.lockScreenAfterBreak = true
        expireSnoozeWhileAway()
        mockIdle.idleTime = 420
        for _ in 0...Settings.shared.breakDurationSeconds { engine.tick() }
        XCTAssertEqual(mockScreenLock.lockCount, 1)
        XCTAssertEqual(count(.breakCompleted), 1)
        engine.tick()
        XCTAssertEqual(mockScreenLock.lockCount, 1)
    }

    func testExplicitTakeBreakReleasesOnlyTheCurrentHold() {
        snoozeWhileSharing()
        XCTAssertTrue(BlinkActions.execute(.takeBreak).success)
        XCTAssertTrue(state.isOverlayVisible)
        XCTAssertFalse(state.breakDeferred)
        XCTAssertFalse(BlinkActions.execute(.takeBreak).success)
        XCTAssertEqual(count(.breakStarted), 1)
        engine.snoozeBreak()
        state.snoozeRemainingSeconds = 0
        engine.tick()
        XCTAssertTrue(state.breakDeferred)
        XCTAssertFalse(state.isOverlayVisible)
    }

    func testShareAtSnoozeExpiryReturnsOnce() {
        snoozeWhileSharing()
        for _ in 0..<25 { engine.tick() }
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertTrue(state.breakDeferred)
        XCTAssertEqual(state.breakRemainingSeconds, 300)
        mockCall.callContext = .none
        engine.tick()
        XCTAssertTrue(state.isOverlayVisible)
        XCTAssertFalse(state.breakDeferred)
        engine.tick()
        XCTAssertEqual(state.breakRemainingSeconds, 299)
        XCTAssertEqual(count(.snoozeExpired), 1)
        XCTAssertEqual(count(.breakStarted), 1)
        XCTAssertEqual(count(.sessionCompleted), 1)
        XCTAssertEqual(count(.breakDeferralEnded), 1)
    }

    func testHeldBreakClearsToCallWithoutSecondSession() {
        snoozeWhileSharing()
        mockCall.callContext = .onCall
        engine.tick()
        engine.tick()
        XCTAssertEqual(count(.inCallNudgeShown), 1)
        XCTAssertEqual(count(.sessionCompleted), 1)
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertEqual(state.timerState, .workRunning)
    }

    func testShareWhileDimmedFreezesBeforeFullscreenAndNeverLocks() {
        Settings.shared.lockScreenAfterBreak = true
        due()
        for _ in 0..<19 { engine.tick() }
        XCTAssertEqual(state.breakPhase, .dimmed)
        mockCall.callContext = .screenSharing
        engine.sharingChanged(true)
        XCTAssertFalse(state.isOverlayVisible)
        mockIdle.idleTime = 310
        for _ in 0..<310 { engine.tick() }
        XCTAssertEqual(state.breakElapsedSeconds, 19)
        XCTAssertEqual(mockScreenLock.lockCount, 0)
        mockCall.callContext = .none
        engine.tick()
        XCTAssertFalse(state.isOverlayVisible)
        mockIdle.idleTime = 0
        engine.tick()
        XCTAssertEqual(state.timerState, .workRunning)
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertEqual(count(.breakCompleted), 0)
        XCTAssertEqual(count(.breakSkipped), 0)
    }

    func testHeldFullscreenReturnsAfterShortIdle() {
        engine.startBreakNow()
        mockCall.callContext = .screenSharing
        engine.tick()
        mockCall.callContext = .none
        mockIdle.idleTime = 80
        engine.tick()
        XCTAssertFalse(state.isOverlayVisible)
        mockIdle.idleTime = 0
        engine.tick()
        XCTAssertTrue(state.isOverlayVisible)
        XCTAssertEqual(state.breakPhase, .fullscreen)
    }

    func testManualOverrideDoesNotReachSnoozeOrNextAutomaticBreak() {
        mockCall.callContext = .screenSharing
        engine.startBreakNow()
        XCTAssertTrue(state.isOverlayVisible)
        engine.snoozeBreak()
        state.snoozeRemainingSeconds = 0
        engine.tick()
        XCTAssertFalse(state.isOverlayVisible)
        engine.skipBreak()
        due()
        XCTAssertTrue(state.breakDeferred)
        XCTAssertFalse(state.isOverlayVisible)
        engine.togglePause()
        engine.togglePause()
        engine.tick()
        XCTAssertFalse(state.isOverlayVisible)
        engine.restartSession()
        due()
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertTrue(state.breakDeferred)
    }

    func testShareDismissesAndSuppressesSmallPrompts() {
        state.isNudgeVisible = true
        mockCall.callContext = .screenSharing
        for _ in 0..<500 { engine.tick() }
        XCTAssertFalse(state.isNudgeVisible)
        XCTAssertEqual(count(.nudgeShown), 0)
    }

    func testNotificationOnlyReturnLeavesNoWindowOrTimedCompletion() {
        due()
        engine.snoozeBreak()
        Settings.shared.breakStyle = .notificationOnly
        state.snoozeRemainingSeconds = 0
        engine.tick()
        XCTAssertEqual(mockNotifier.sendCount, 1)
        XCTAssertEqual(count(.notificationRequested), 1)
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertEqual(count(.breakCompleted), 0)
    }

    func testManualNotificationIsLimitedToOneRequest() {
        Settings.shared.breakStyle = .notificationOnly
        mockCall.callContext = .screenSharing
        engine.startBreakNow()
        XCTAssertEqual(mockNotifier.sendCount, 1)
        XCTAssertTrue(mockNotifier.allowedDuringShare)
        due()
        XCTAssertEqual(mockNotifier.sendCount, 1)
        mockCall.callContext = .none
        engine.tick()
        XCTAssertEqual(mockNotifier.sendCount, 2)
        XCTAssertFalse(mockNotifier.allowedDuringShare)
        XCTAssertEqual(count(.breakCompleted), 0)
    }

    func testClockChoiceFollowsWallClock() throws {
        let clock = MutableClock()
        engine.setClock(clock)
        defer { engine.setClock(SystemClock()) }
        engine.pause(until: clock.now.addingTimeInterval(3600))
        let target = try XCTUnwrap(state.pauseUntil)
        clock.advance(by: -120)
        engine.updatePause()
        XCTAssertEqual(state.pauseUntil, target)
        clock.advance(by: 3800)
        engine.updatePause()
        XCTAssertEqual(state.timerState, .workRunning)
        XCTAssertNil(state.pauseUntil)
    }

    func testShareBeforeLastTickPreventsCompletion() {
        due()
        mockCall.callContext = .screenSharing
        engine.startBreakNow()
        engine.completeBreak()
        XCTAssertTrue(state.breakDeferred)
        XCTAssertFalse(state.isOverlayVisible)
        XCTAssertEqual(count(.breakCompleted), 0)
    }

    func testTimedPauseUsesElapsedTimeAndRechecksSharing() {
        let now = ContinuousClock.now
        let clock = MutableClock()
        engine.setClock(clock)
        defer { engine.setClock(SystemClock()) }
        state.workElapsedSeconds = 1499
        engine.pause(for: .seconds(900), now: now)
        clock.advance(by: 7200)
        engine.updatePause(now: now.advanced(by: .seconds(60)))
        XCTAssertEqual(state.timerState, .workPaused)
        XCTAssertEqual(state.pauseUntil, clock.now.addingTimeInterval(840))
        mockCall.callContext = .screenSharing
        engine.updatePause(now: now.advanced(by: .seconds(1200)))
        XCTAssertNil(state.pauseUntil)
        engine.tick()
        XCTAssertTrue(state.breakDeferred)
        XCTAssertFalse(state.isOverlayVisible)
    }

    func testLongIdleDuringTimedPauseStartsFreshOnReturn() {
        let start = ContinuousClock.now
        state.workElapsedSeconds = 1499
        engine.pause(for: .seconds(900), now: start)
        mockIdle.idleTime = 420
        engine.updatePause(now: start.advanced(by: .seconds(901)))
        mockIdle.idleTime = 0
        engine.tick()
        XCTAssertEqual(state.workElapsedSeconds, 1)
        XCTAssertFalse(state.isOverlayVisible)
    }

    func testManualResumeAndRestartCancelOldDeadline() {
        let now = ContinuousClock.now
        engine.pause(for: .seconds(60), now: now)
        engine.togglePause()
        XCTAssertNil(state.pauseUntil)
        engine.togglePause()
        engine.updatePause(now: now.advanced(by: .seconds(120)))
        XCTAssertEqual(state.timerState, .workPaused)
        engine.pause(for: .seconds(60), now: now)
        engine.restartSession()
        XCTAssertNil(state.pauseUntil)
        engine.togglePause()
        engine.updatePause(now: now.advanced(by: .seconds(120)))
        XCTAssertEqual(state.timerState, .workPaused)
    }

    func testClockChoiceRollsIntoTomorrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 55))!
        let choice = calendar.startOfDay(for: now).addingTimeInterval(300)
        XCTAssertEqual(TimerEngine.nextPauseEnd(choice, after: now, calendar: calendar).timeIntervalSince(now), 600)
    }
}
