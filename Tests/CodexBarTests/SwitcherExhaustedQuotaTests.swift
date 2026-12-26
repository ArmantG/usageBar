import AppKit
import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct SwitcherExhaustedQuotaTests {
    @Test(arguments: [false, true])
    func `named family switcher follows selected weekly allowance`(_ showUsed: Bool) {
        let id = "antigravity-quota-summary-gemini-weekly"
        let snapshot = UsageSnapshot(
            primary: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil),
            secondary: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil),
            tertiary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: id,
                    title: "Gemini weekly",
                    window: RateWindow(usedPercent: 6, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-3p-weekly",
                    title: "Claude/GPT weekly",
                    window: RateWindow(usedPercent: 84, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
            ],
            updatedAt: Date())
        #expect(StatusItemController.switcherWeeklyMetricPercent(
            for: .antigravity,
            snapshot: snapshot,
            showUsed: showUsed,
            percentWindowPreference: .extra(id: id)) == (showUsed ? 6 : 94))
    }

    @Test(arguments: [false, true])
    func `automatic switcher shows exhausted rolling and monthly allowances`(_ showUsed: Bool) {
        let cases: [(Double, Double?, Double)] = [(20, 40, 100), (20, nil, 100), (100, 40, 30)]
        for (rolling, weekly, monthly) in cases {
            let snapshot = Self.snapshot(rolling: rolling, weekly: weekly, monthly: monthly)
            let percent = StatusItemController.switcherWeeklyMetricPercent(
                for: .opencodego,
                snapshot: snapshot,
                showUsed: showUsed)
            #expect(percent == (showUsed ? 100 : 0))
        }
    }

    @Test(arguments: [false, true])
    func `automatic switcher shows five hour availability while weekly and monthly remain healthy`(_ showUsed: Bool) {
        let cases: [(Double, Double?, Double)] = [
            (20, 40, 90), (20, nil, 90), (90, 40, 30), (20, 90, 30),
        ]
        for (rolling, weekly, monthly) in cases {
            let snapshot = Self.snapshot(rolling: rolling, weekly: weekly, monthly: monthly)
            let percent = StatusItemController.switcherWeeklyMetricPercent(
                for: .opencodego,
                snapshot: snapshot,
                showUsed: showUsed)
            #expect(percent == (showUsed ? rolling : 100 - rolling))
        }
    }

    @Test
    func `automatic switcher uses five hour progress when all allowances are healthy`() {
        let percent = StatusItemController.switcherWeeklyMetricPercent(
            for: .opencodego,
            snapshot: Self.snapshot(monthly: 30),
            showUsed: false)
        #expect(percent == 80)
    }

    @Test(arguments: [MenuBarMetricPreference.primary, .secondary, .tertiary])
    func `explicit preferences still reflect exhausted monthly cap on five hour switcher`(_ preference: MenuBarMetricPreference) {
        #expect(StatusItemController.switcherWeeklyMetricPercent(
            for: .opencodego,
            snapshot: Self.snapshot(monthly: 100),
            showUsed: false,
            preference: preference) == 0)
    }

    @Test
    func `claude switcher ignores exhausted tertiary model carve out while weekly stays healthy`() {
        #expect(StatusItemController.switcherWeeklyMetricPercent(
            for: .claude,
            snapshot: Self.snapshot(monthly: 100),
            showUsed: false) == 80)
    }

    @Test(arguments: [UsageProvider.codex, .commandcode, .opencodego])
    func `five hour switcher drops to zero when a longer account cap exhausts`(_ provider: UsageProvider) {
        #expect(StatusItemController.switcherWeeklyMetricPercent(
            for: provider,
            snapshot: Self.snapshot(rolling: 0, weekly: 100, monthly: 30),
            showUsed: false) == 0)
        #expect(StatusItemController.switcherWeeklyMetricPercent(
            for: provider,
            snapshot: Self.snapshot(rolling: 15, weekly: 40, monthly: 30),
            showUsed: false) == 85)
    }

    @MainActor
    @Test
    func `native switcher empties the exhausted bar and restores five hour progress after refresh`() throws {
        var snapshot = Self.snapshot(monthly: 100)
        let view = Self.switcher(snapshot: { snapshot })
        view.updateConstraintsForSubtreeIfNeeded()
        view.layoutSubtreeIfNeeded()
        #expect(view._test_quotaIndicatorFillRatios().last == 0)
        #expect(view._test_quotaIndicatorFillFrames().last?.width == 0)

        snapshot = Self.snapshot(monthly: 30)
        view.updateQuotaIndicators()
        view.layoutSubtreeIfNeeded()
        #expect(view._test_quotaIndicatorFillRatios().last == 0.8)
        #expect(try #require(view._test_quotaIndicatorFillFrames().last).width > 0)
    }

    @MainActor
    @Test
    func `render synthetic constrained quota switcher`() throws {
        guard let output = ProcessInfo.processInfo.environment["CODEXBAR_SWITCHER_QUOTA_PROOF_PATH"] else { return }
        let snapshot = Self.snapshot(monthly: 90)
        let view = Self.switcher(snapshot: { snapshot })
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 150))
        container.appearance = NSAppearance(named: .aqua)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.white.cgColor
        let title = NSTextField(labelWithString: "OpenCode Go — monthly quota is tightest")
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        title.frame = NSRect(x: 20, y: 111, width: 380, height: 22)
        let detail = NSTextField(labelWithString: "Used: rolling 20% · weekly 40% · monthly 90%")
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        detail.frame = NSRect(x: 20, y: 83, width: 380, height: 20)
        view.frame.origin = NSPoint(x: 20, y: 33)
        container.addSubview(title)
        container.addSubview(detail)
        container.addSubview(view)
        container.updateConstraintsForSubtreeIfNeeded()
        container.layoutSubtreeIfNeeded()
        let ratio = try #require(view._test_quotaIndicatorFillRatios().last)
        let frame = try #require(view._test_quotaIndicatorFillFrames().last)
        #expect(ratio.isFinite && frame.width.isFinite)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 840,
            pixelsHigh: 300,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0))
        bitmap.size = container.bounds.size
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        container.displayIgnoringOpacity(container.bounds, in: context)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: output), options: .atomic)
        print("[switcher-quota-proof] remaining_fill=\(ratio) fill_width=\(frame.width) image=\(output)")
    }

    private static func snapshot(
        rolling: Double = 20,
        weekly: Double? = 40,
        monthly: Double) -> UsageSnapshot
    {
        UsageSnapshot(
            primary: RateWindow(usedPercent: rolling, windowMinutes: 300, resetsAt: nil, resetDescription: nil),
            secondary: weekly.map {
                RateWindow(usedPercent: $0, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)
            },
            tertiary: RateWindow(usedPercent: monthly, windowMinutes: 43200, resetsAt: nil, resetDescription: nil),
            updatedAt: Date(timeIntervalSince1970: 1_788_480_000))
    }

    @MainActor
    private static func switcher(snapshot: @escaping () -> UsageSnapshot) -> ProviderSwitcherView {
        ProviderSwitcherView(
            providers: [.claude, .opencodego],
            selected: .provider(.opencodego),
            includesOverview: false,
            width: 380,
            showsIcons: false,
            iconProvider: { _ in NSImage(size: NSSize(width: 16, height: 16)) },
            weeklyRemainingProvider: { provider in
                provider == .opencodego
                    ? StatusItemController.switcherWeeklyMetricPercent(
                        for: .opencodego,
                        snapshot: snapshot(),
                        showUsed: false)
                    : 60
            },
            onSelect: { _ in })
    }
}
