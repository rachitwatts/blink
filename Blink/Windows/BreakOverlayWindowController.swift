#if os(macOS)
import AppKit
import SwiftUI
import Combine

final class BreakOverlayWindowController {

    // MARK: - Singleton

    static let shared = BreakOverlayWindowController()

    /// When true, `showOverlay` is a no-op. Set by tests so mutating
    /// `AppState.isOverlayVisible` (observed by the live app) never creates
    /// real full-screen overlay windows — which would grab the display.
    static var suppressForTesting = false

    // MARK: - Properties

    /// Full-screen overlay windows (enforced mode, or gentle fullscreen phase)
    private var windows: [NSWindow] = []

    /// Semi-transparent dim windows for gentle mode (one per screen, pass-through)
    private var dimWindows: [NSWindow] = []

    /// Compact floating window for gentle mode phases 1-2
    private var floatingWindow: NSWindow?

    private var displayObserver: Any?
    private var phaseObserver: AnyCancellable?
    private var keyWindow: NSWindow?

    /// Tracks whether we're currently in gentle mode overlay
    private var isGentleMode: Bool = false

    // MARK: - Initialization

    private init() {
        setupDisplayObserver()
        setupPhaseObserver()
    }

    deinit {
        if let observer = displayObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Public API

    @MainActor
    func observeVisibility() -> AnyCancellable {
        // AppState publishes on the main actor, just before the property changes.
        // Dismiss immediately, even when saving the skip to history is slow.
        // Defer presentation until the new phase and visibility are readable.
        AppState.shared.$isOverlayVisible.sink { [weak self] visible in
            guard visible else {
                self?.hideOverlay()
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard AppState.shared.isOverlayVisible else { return }
                self?.showOverlay(initialPhase: AppState.shared.breakPhase)
            }
        }
    }

    /// Show break overlay — dispatches to enforced or gentle based on current settings
    func showOverlay(initialPhase: BreakPhase = .floating) {
        guard !Self.suppressForTesting else { return }
        let style = Settings.shared.breakStyle
        print("[OverlayController] Showing overlay (style: \(style.rawValue), phase: \(initialPhase)) on \(NSScreen.screens.count) screen(s)")

        hideOverlay(animated: false)

        // The branch (fullscreen vs gentle dim+floating) is decided by the pure,
        // unit-tested calculateWindowLayout — the source of issue-#54-class bugs.
        let decision = Self.calculateWindowLayout(
            screenFrames: NSScreen.screens.map(\.frame),
            primaryVisibleFrame: (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame,
            phase: initialPhase,
            breakStyle: style,
            isOverlayVisible: true
        )

        if decision.usesFullscreen {
            isGentleMode = false
            showFullscreenOverlay()
        } else {
            isGentleMode = true
            showGentleOverlay(phase: initialPhase)
        }
    }

    // MARK: - Pure Layout Decision (unit-testable)

    /// Named layout constants (single source for the magic numbers).
    enum LayoutConstants {
        static let floatingSize = CGSize(width: 400, height: 300)
        static let dimmedFloatingSize = CGSize(width: 500, height: 380)
        static let floatingEdgeInset: CGFloat = 20
        static let floatingDimOpacity: CGFloat = 0.2
        static let dimmedDimOpacity: CGFloat = 0.5
    }

    /// What windows should exist for a given screen configuration + phase.
    /// Pure value type so the decision can be asserted without creating windows.
    struct WindowLayoutDecision: Equatable {
        var fullscreenFrames: [CGRect] = []
        var dimFrames: [CGRect] = []
        var dimOpacity: CGFloat = 0
        var floatingFrame: CGRect?

        var usesFullscreen: Bool { !fullscreenFrames.isEmpty }
        var isEmpty: Bool { fullscreenFrames.isEmpty && dimFrames.isEmpty && floatingFrame == nil }
    }

    /// Top-right placement of the gentle floating popup within a screen's
    /// visible frame, inset from the bottom-right corner.
    static func floatingFrame(in visibleFrame: CGRect,
                              size: CGSize,
                              inset: CGFloat = LayoutConstants.floatingEdgeInset) -> CGRect {
        CGRect(x: visibleFrame.maxX - size.width - inset,
               y: visibleFrame.minY + inset,
               width: size.width,
               height: size.height)
    }

    /// Decide the overlay window layout for the given inputs.
    ///
    /// This is the #54-class seam: layout is computed from explicit screen
    /// frames (not a live `NSScreen.screens` read), so monitor connect/
    /// disconnect mid-break is reproducible and testable.
    ///
    /// `showOverlay` consumes `usesFullscreen` to pick the branch. The gentle
    /// animated phase-transition path (`showGentleOverlay`) derives its opacity
    /// and floating frame from the SAME `LayoutConstants` / `floatingFrame`
    /// helpers this function uses, so the two cannot silently diverge. Routing
    /// that animated path through this decision wholesale is a tracked
    /// follow-up (the WindowPresenter/DisplayChangeListener refactor).
    static func calculateWindowLayout(screenFrames: [CGRect],
                                      primaryVisibleFrame: CGRect?,
                                      phase: BreakPhase,
                                      breakStyle: BreakStyle,
                                      isOverlayVisible: Bool) -> WindowLayoutDecision {
        guard isOverlayVisible else { return WindowLayoutDecision() }

        let isGentle = breakStyle == .gentle && phase != .fullscreen
        guard isGentle else {
            // Enforced mode, or the gentle fullscreen phase: one cover per screen.
            return WindowLayoutDecision(fullscreenFrames: screenFrames)
        }

        let opacity = phase == .dimmed ? LayoutConstants.dimmedDimOpacity : LayoutConstants.floatingDimOpacity
        let size = phase == .dimmed ? LayoutConstants.dimmedFloatingSize : LayoutConstants.floatingSize
        let floating = primaryVisibleFrame.map { floatingFrame(in: $0, size: size) }
        return WindowLayoutDecision(dimFrames: screenFrames, dimOpacity: opacity, floatingFrame: floating)
    }

    /// Hide all overlay windows
    private var pendingEscape: Task<Void, Never>?

    @MainActor func escapePressed() {
        guard AppState.shared.isOverlayVisible, AppState.shared.breakPhase == .fullscreen else { return }
        if let pendingEscape {
            pendingEscape.cancel()
            self.pendingEscape = nil
            TimerEngine.shared.skipBreak()
        } else {
            pendingEscape = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                pendingEscape = nil
                guard AppState.shared.isOverlayVisible else { return }
                TimerEngine.shared.snoozeBreak()
            }
        }
    }

    func hideOverlay(animated: Bool = true) {
        pendingEscape?.cancel()
        pendingEscape = nil
        print("[OverlayController] Hiding overlay")

        let allWindows = windows + dimWindows + [floatingWindow].compactMap { $0 }
        windows.removeAll()
        dimWindows.removeAll()
        floatingWindow = nil
        keyWindow = nil
        isGentleMode = false

        for window in allWindows {
            window.orderOut(nil)
        }
    }

    // MARK: - Private: Enforced Mode (existing behavior)

    private func showFullscreenOverlay() {
        for screen in NSScreen.screens {
            let window = createFullscreenWindow(for: screen)
            windows.append(window)
        }

        for window in windows {
            showWindow(window)
        }

        if let firstWindow = windows.first {
            firstWindow.makeKey()
            keyWindow = firstWindow
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    private func createFullscreenWindow(for screen: NSScreen) -> NSWindow {
        let window = KeyableWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true

        let overlayView = BreakOverlayView()
        let hostingView = KeyableHostingView(rootView: overlayView)
        window.contentView = hostingView

        if let contentView = window.contentView {
            hostingView.frame = contentView.bounds
            hostingView.autoresizingMask = [.width, .height]
        }

        window.setFrame(screen.frame, display: true)
        return window
    }

    // MARK: - Private: Gentle Mode

    private func showGentleOverlay(phase: BreakPhase) {
        switch phase {
        case .floating:
            showDimOverlays(opacity: LayoutConstants.floatingDimOpacity)
            showFloatingWindow(size: LayoutConstants.floatingSize)

        case .dimmed:
            // Animate the existing windows during a normal phase transition, but
            // create them at the dimmed state if none exist — e.g. when re-showing
            // after a display-change teardown (issue #54).
            if dimWindows.isEmpty {
                showDimOverlays(opacity: LayoutConstants.dimmedDimOpacity)
            } else {
                animateDimOpacity(to: LayoutConstants.dimmedDimOpacity)
            }
            if floatingWindow == nil {
                showFloatingWindow(size: LayoutConstants.dimmedFloatingSize)
            } else {
                animateFloatingWindowGrow()
            }

        case .fullscreen:
            tearDownGentleWindows()
            showFullscreenOverlay()
        }
    }

    private func showDimOverlays(opacity: CGFloat) {
        for screen in NSScreen.screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )

            window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = false
            window.backgroundColor = NSColor.black.withAlphaComponent(opacity)
            window.hasShadow = false
            window.animationBehavior = .none
            window.ignoresMouseEvents = true

            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            dimWindows.append(window)
        }
    }

    private func showFloatingWindow(size: NSSize) {
        guard let primaryScreen = NSScreen.main ?? NSScreen.screens.first else { return }

        let window = Self.makeReminderPanel(on: primaryScreen, size: size)
        showWindow(window)
        floatingWindow = window
    }

    // Build the actual hosted panel separately so tests can lay it out offscreen.
    static func makeReminderPanel(on screen: NSScreen, size: NSSize) -> NSPanel {
        let frame = floatingFrame(in: screen.visibleFrame, size: size)

        // A nonactivating panel lets the editor keep its key window, even
        // when a user clicks a break button. Keyboard actions live in the menu.
        let window = ReminderPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false, screen: screen)
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true

        let floatingView = GentleBreakFloatingView()
        let hostingView = ReminderHostingView(rootView: floatingView)
        // AppKit owns both panel frames. SwiftUI's minimum height measures
        // the instruction at its narrowest width, sometimes over 1,000 pt.
        hostingView.sizingOptions = []
        window.contentView = hostingView

        hostingView.autoresizingMask = [.width, .height]
        window.setFrame(frame, display: true)
        return window
    }

    private func animateDimOpacity(to opacity: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            for window in dimWindows {
                window.animator().backgroundColor = NSColor.black.withAlphaComponent(opacity)
            }
        }
    }

    private func animateFloatingWindowGrow() {
        guard let window = floatingWindow,
              let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let newFrame = Self.floatingFrame(in: screen.visibleFrame, size: LayoutConstants.dimmedFloatingSize)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            window.animator().setFrame(newFrame, display: true)
        }
    }

    private func tearDownGentleWindows() {
        for window in dimWindows {
            window.orderOut(nil)
        }
        dimWindows.removeAll()

        floatingWindow?.orderOut(nil)
        floatingWindow = nil
        keyWindow = nil
    }

    // MARK: - Private: Phase Observer

    private func setupPhaseObserver() {
        Task { @MainActor in
            phaseObserver = AppState.shared.$breakPhase
                .removeDuplicates()
                .dropFirst()
                .sink { [weak self] phase in
                    guard let self, self.isGentleMode, AppState.shared.isOverlayVisible else { return }
                    self.showGentleOverlay(phase: phase)
                }
        }
    }

    // MARK: - Private: Animation

    private func showWindow(_ window: NSWindow) {
        let shouldAnimate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if shouldAnimate {
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                window.animator().alphaValue = 1
            }
        } else {
            window.alphaValue = 1
            window.orderFrontRegardless()
        }
    }

    // MARK: - Private: Display Changes

    private func setupDisplayObserver() {
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDisplayChange()
        }
    }

    private func handleDisplayChange() {
        let hasAnyWindows = !windows.isEmpty || !dimWindows.isEmpty || floatingWindow != nil
        guard hasAnyWindows else { return }
        print("[OverlayController] Display configuration changed, updating windows")

        // The notification fires on the main queue (the main-actor executor),
        // so it's safe to read the @MainActor-isolated AppState synchronously.
        let (isVisible, phase) = MainActor.assumeIsolated {
            (AppState.shared.isOverlayVisible, AppState.shared.breakPhase)
        }

        // If the break already ended, tear down any leftover windows rather than
        // recreating a stale overlay (prevents the stuck 0:00 popup, issue #54).
        guard isVisible else {
            hideOverlay(animated: false)
            return
        }

        // Re-show using the CURRENT phase so an active fullscreen break stays
        // fullscreen on the remaining display instead of collapsing back to the
        // floating popup (issue #54).
        showOverlay(initialPhase: phase)
    }
}

// MARK: - KeyableWindow

private final class ReminderHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

// MARK: - KeyableHostingView

final class KeyableHostingView<Content: View>: NSHostingView<Content> {

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            guard !event.isARepeat, window?.isKeyWindow == true else { return }
            BreakOverlayWindowController.shared.escapePressed()
        } else {
            super.keyDown(with: event)
        }
    }
}

// MARK: - Notification Name

extension Notification.Name {
    static let breakOverlayEscPressed = Notification.Name("breakOverlayEscPressed")
}

#endif
