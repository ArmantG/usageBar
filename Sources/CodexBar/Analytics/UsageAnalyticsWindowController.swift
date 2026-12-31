import AppKit
import CodexBarCore
import SwiftUI

enum UsageAnalyticsWindowIdentity {
    static let identifier = "com.steipete.codexbar.usage-analytics"
    static let frameAutosaveName = "CodexBar.UsageAnalyticsWindow"
}

@MainActor
final class UsageAnalyticsPresenter {
    static let shared = UsageAnalyticsPresenter()

    private var windowController: UsageAnalyticsWindowController?

    func present(
        store: UsageStore,
        settings: SettingsStore,
        agentSessions: AgentSessionsStore,
        initialTab: UsageAnalyticsTab? = nil,
        openFloatingMonitor: @escaping @MainActor (FloatingMonitorTarget?) -> Void)
    {
        let controller = self.windowController ?? UsageAnalyticsWindowController(
            store: store,
            settings: settings,
            agentSessions: agentSessions,
            openFloatingMonitor: openFloatingMonitor)
        self.windowController = controller
        if let initialTab {
            controller.selectTab(initialTab)
        }
        controller.present()
    }

    func closeForShutdown() {
        self.windowController?.close()
        self.windowController = nil
    }
}

@MainActor
final class UsageAnalyticsWindowController: NSWindowController, NSWindowDelegate {
    private let model: UsageAnalyticsModel
    private let openFloatingMonitor: @MainActor (FloatingMonitorTarget?) -> Void
    private var frameWhenClosed: NSRect?

    init(
        store: UsageStore,
        settings: SettingsStore,
        agentSessions: AgentSessionsStore,
        openFloatingMonitor: @escaping @MainActor (FloatingMonitorTarget?) -> Void)
    {
        self.model = UsageAnalyticsModel(
            store: store,
            settings: settings,
            agentSessions: agentSessions)
        self.openFloatingMonitor = openFloatingMonitor

        let size = NSSize(width: 1080, height: 720)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.identifier = NSUserInterfaceItemIdentifier(UsageAnalyticsWindowIdentity.identifier)
        window.title = L("UsageBar Analytics")
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = NSSize(width: 860, height: 560)
        if !window.setFrameUsingName(UsageAnalyticsWindowIdentity.frameAutosaveName) {
            window.center()
        }
        window.setFrameAutosaveName(UsageAnalyticsWindowIdentity.frameAutosaveName)

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func selectTab(_ tab: UsageAnalyticsTab) {
        self.model.selectedTab = tab
    }

    func present() {
        guard let window = self.window else { return }
        if window.contentViewController == nil {
            let rootView = UsageAnalyticsView(
                model: self.model,
                onPopOutMonitor: self.openFloatingMonitor)
                .codexBarLocalized()
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            window.contentViewController = hosting
        }
        if let savedFrame = self.frameWhenClosed {
            self.frameWhenClosed = nil
            window.setFrame(savedFrame, display: false)
        }
        self.model.activate()
        let attemptID = DockIconController.shared.promote(presentationTimeout: .seconds(5))
        NSApp.activate(ignoringOtherApps: true)
        self.showWindow(nil)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        DockIconController.shared.windowsMayHaveChanged()
        DockIconController.shared.finishPresentationAttempt(attemptID)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = self.window else { return }
        let frame = window.frame
        self.frameWhenClosed = frame
        window.contentViewController = nil
        window.contentView = NSView()
        window.setFrame(frame, display: false)
    }
}
