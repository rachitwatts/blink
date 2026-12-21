#if os(macOS)
import AppKit
import SwiftUI
import SwiftData

/// Controls the Dashboard window
///
/// Shows a standalone window with analytics dashboard.
/// Window is non-modal and resizable.
/// Must be configured with a ModelContainer before showing (see `BlinkApp.init`).
///
/// Usage: `DashboardWindowController.shared.showDashboard()`
@MainActor
final class DashboardWindowController {

    // MARK: - Singleton

    static let shared = DashboardWindowController()

    // MARK: - Properties

    private var window: NSWindow?
    private var modelContainer: ModelContainer?

    // MARK: - Initialization

    private init() {}

    // MARK: - Configuration

    /// Configure with a SwiftData container for analytics queries
    func configure(with container: ModelContainer) {
        self.modelContainer = container
    }

    // MARK: - Public API

    /// Show the dashboard window, or bring it to front if already open
    func showDashboard(tab: DashboardTab? = nil, weekEndingBefore: Date? = nil) {
        let targetTab = tab ?? .today

        // If window exists, bring to front (reuse even if closed)
        if let existingWindow = window {
            if tab != nil {
                updateTab(targetTab, weekEndingBefore: weekEndingBefore)
            }
            existingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let container = modelContainer else {
            print("[DashboardWindowController] ModelContainer not configured")
            return
        }

        // Create new window
        let dashboardView = DashboardView(initialTab: targetTab, weekEndingBefore: weekEndingBefore)
            .modelContainer(container)
        let hostingController = NSHostingController(rootView: dashboardView)

        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.title = "Blink Dashboard"
        newWindow.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        newWindow.setContentSize(NSSize(width: 700, height: 600))
        newWindow.minSize = NSSize(width: 600, height: 500)
        newWindow.center()
        newWindow.isReleasedWhenClosed = false
        newWindow.setFrameAutosaveName("DashboardWindow")

        // Store reference
        window = newWindow

        // Show window
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func updateTab(_ tab: DashboardTab, weekEndingBefore: Date?) {
        guard let window, let container = modelContainer else { return }
        let dashboardView = DashboardView(initialTab: tab, weekEndingBefore: weekEndingBefore).modelContainer(container)
        window.contentViewController = NSHostingController(rootView: dashboardView)
    }
}

#endif
