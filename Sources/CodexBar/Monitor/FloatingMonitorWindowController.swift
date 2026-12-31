import AppKit
import CodexBarCore
import SwiftUI

enum FloatingMonitorWindowIdentity {
    static let identifier = "com.steipete.codexbar.floating-monitor"
    static let frameAutosaveName = "CodexBar.FloatingMonitorWindow"
}

@MainActor
final class FloatingMonitorPresenter {
    static let shared = FloatingMonitorPresenter()

    private var windowController: FloatingMonitorWindowController?

    var isVisible: Bool {
        self.windowController?.window?.isVisible == true
    }

    func present(
        store: UsageStore,
        settings: SettingsStore,
        initialTarget: FloatingMonitorTarget? = nil,
        openAnalytics: @escaping @MainActor () -> Void)
    {
        let controller = self.windowController ?? FloatingMonitorWindowController(
            store: store,
            settings: settings,
            openAnalytics: openAnalytics)
        self.windowController = controller
        if let initialTarget {
            controller.selectTarget(initialTarget)
        }
        controller.present()
    }

    func toggle(
        store: UsageStore,
        settings: SettingsStore,
        openAnalytics: @escaping @MainActor () -> Void)
    {
        if let window = self.windowController?.window, window.isVisible {
            window.close()
        } else {
            self.present(store: store, settings: settings, openAnalytics: openAnalytics)
        }
    }

    func closeForShutdown() {
        self.windowController?.close()
        self.windowController = nil
    }
}

@MainActor
final class FloatingMonitorWindowController: NSWindowController, NSWindowDelegate {
    private let model: FloatingMonitorModel
    private var frameWhenClosed: NSRect?

    init(
        store: UsageStore,
        settings: SettingsStore,
        openAnalytics: @escaping @MainActor () -> Void)
    {
        let model = FloatingMonitorModel(store: store, settings: settings)
        model.onOpenAnalytics = openAnalytics
        self.model = model

        let initialSize = Self.preferredSize(for: model.density)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.identifier = NSUserInterfaceItemIdentifier(FloatingMonitorWindowIdentity.identifier)
        panel.title = L("UsageBar Monitor")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = model.isPinnedOnTop ? .floating : .normal
        panel.contentMinSize = NSSize(width: 310, height: 210)
        panel.contentMaxSize = NSSize(width: 680, height: 760)
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.standardWindowButton(.closeButton)?.isHidden = true

        if !panel.setFrameUsingName(FloatingMonitorWindowIdentity.frameAutosaveName) {
            Self.positionTopRight(panel)
        }
        panel.setFrameAutosaveName(FloatingMonitorWindowIdentity.frameAutosaveName)

        super.init(window: panel)
        panel.delegate = self

        model.onPinnedStateChanged = { [weak self] pinned in
            self?.window?.level = pinned ? .floating : .normal
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func selectTarget(_ target: FloatingMonitorTarget) {
        self.model.selectedTarget = target
    }

    func present() {
        guard let window = self.window else { return }
        if window.contentViewController == nil {
            let rootView = FloatingMonitorView(
                model: self.model,
                onClose: { [weak self] in
                    self?.close()
                })
                .codexBarLocalized()
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            window.contentViewController = hosting
        }
        if let savedFrame = self.frameWhenClosed {
            self.frameWhenClosed = nil
            window.setFrame(savedFrame, display: false)
        }
        window.level = self.model.isPinnedOnTop ? .floating : .normal
        self.showWindow(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = self.window else { return }
        let frame = window.frame
        self.frameWhenClosed = frame
        window.contentViewController = nil
        window.contentView = NSView()
        window.setFrame(frame, display: false)
    }

    private static func preferredSize(for density: FloatingMonitorDensity) -> NSSize {
        switch density {
        case .compact:
            NSSize(width: 340, height: 260)
        case .expanded:
            NSSize(width: 380, height: 420)
        }
    }

    private static func positionTopRight(_ window: NSWindow) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            window.center()
            return
        }
        let visible = screen.visibleFrame
        let size = window.frame.size
        let origin = NSPoint(
            x: visible.maxX - size.width - 20,
            y: visible.maxY - size.height - 20)
        window.setFrameOrigin(origin)
    }
}
