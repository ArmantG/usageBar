import AppKit
import CodexBarCore
import Testing
@testable import CodexBar

@MainActor
struct MenuBarExhaustedCountdownTests {
    private let now = Date(timeIntervalSince1970: 1_752_768_000)

    @Test
    func `depleted percentages announce the countdown and cache only visible minute changes`() {
        let cache = MenuBarLayoutTitleCache()
        let renderer = MenuBarLayoutRenderer(cache: cache)
        let data = self.data(reset: self.now.addingTimeInterval(45 * 60))
        let layout = MenuBarLayout(lines: [[.percent(window: .automatic)]])
        func render(_ seconds: TimeInterval, enabled: Bool = true) -> MenuBarLayoutRenderedTitle {
            renderer.render(
                layout: layout, data: data, icon: nil,
                options: self.options(now: self.now.addingTimeInterval(seconds), enabled: enabled))
        }

        let result = render(0)
        #expect(result.attributedTitle.string == "× 45m")
        #expect(result.accessibilityLabel.contains("Exhausted, resets in 45m"))
        let color = result.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        #expect(color == .systemRed)
        #expect(render(59).attributedTitle.string == "× 45m")
        #expect(cache.count == 1)
        #expect(render(60).attributedTitle.string == "× 44m")
        #expect(cache.count == 2)
        #expect(render(60, enabled: false).attributedTitle.string == "0%")
        #expect(render(45 * 60).attributedTitle.string == "0%")
    }

    @Test
    func `missing past and live resets retain ordinary percentages`() {
        let renderer = MenuBarLayoutRenderer()
        for reset in [nil, self.now.addingTimeInterval(-1), self.now] {
            let result = renderer.render(
                layout: MenuBarLayout(lines: [[.percent(window: .automatic)]]),
                data: self.data(reset: reset), icon: nil, options: self.options(now: self.now))
            #expect(result.attributedTitle.string == "0%")
        }
        let future = self.now.addingTimeInterval(8100)
        let live = self.data(reset: future, used: 80)
        #expect(MenuBarLayoutRenderer.exhaustedCountdownText(window: live.primary, now: self.now) == nil)
        #expect(MenuBarLayoutRenderer.exhaustedCountdownText(
            window: self.data(reset: future, used: 102).primary, now: self.now) == "× 2h 15m")
    }

    @Test
    func `semantic lane and named extra preserve window tags and update independently`() {
        let renderer = MenuBarLayoutRenderer()
        let data = self.data(reset: self.now.addingTimeInterval(2700))
        for (token, prefix) in [
            (MenuBarLayoutToken.percent(window: .session), "T"),
            (.lanePercent(lane: .primary), "T"),
            (.extraPercent(id: "cursor-grok-bot"), "GB"),
        ] {
            let layout = MenuBarLayout(lines: [[token]])
            let first = renderer.render(layout: layout, data: data, icon: nil, options: self.options(now: self.now))
            #expect(first.attributedTitle.string == "\(prefix) × 45m")
            let later = renderer.render(
                layout: layout, data: data, icon: nil, options: self.options(now: self.now.addingTimeInterval(120)))
            #expect(later.attributedTitle.string == "\(prefix) × 43m")
        }
    }

    private func options(now: Date, enabled: Bool = true) -> MenuBarLayoutRenderOptions {
        MenuBarLayoutRenderOptions(
            size: .regular,
            highContrast: false,
            showUsed: false,
            conditionals: [],
            appearanceName: "aqua",
            isDebugApp: false,
            now: now,
            colorPace: true,
            showsResetTimeWhenExhausted: enabled)
    }

    private func data(reset: Date?, used: Double = 100) -> MenuBarLayoutRenderData {
        let rate = RateWindow(usedPercent: used, windowMinutes: 300, resetsAt: reset, resetDescription: nil)
        let window = MenuBarLayoutRenderWindow(rate)
        let extra = NamedRateWindow(id: "cursor-grok-bot", title: "Grok Bot", window: rate)
        return MenuBarLayoutRenderData(
            provider: .cursor,
            iconKey: "cursor",
            providerName: "Cursor",
            accountLabel: nil,
            laneLabels: MenuBarLayoutLaneLabels(provider: .cursor, snapshot: nil),
            primary: window,
            secondary: nil,
            tertiary: nil,
            extraRateWindows: [MenuBarLayoutRenderExtra(extra)],
            session: window,
            weekly: nil,
            scopedWeekly: nil,
            scopedWeeklyTitle: nil,
            automatic: window,
            automaticText: nil,
            sessionPace: nil,
            weeklyPace: nil,
            automaticPace: nil,
            runsOut: nil,
            balance: nil,
            costToday: nil,
            cost30d: nil,
            metrics: .unavailable)
    }
}
