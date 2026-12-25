import AppKit
import Foundation
import Testing
@testable import CodexBar
@testable import CodexBarCore

@MainActor
struct AntigravityWeeklyLayoutTests {
    @Test
    func `Claude-only agy chips and pinned clocks follow the roster without changing buckets`() throws {
        let json = """
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
          {"id":"gemini-5h","window":"5h","remaining_fraction":0.90,"reset_time":"2026-09-12T17:00:00Z"}
        ]},{"name":"Claude and GPT models",
        "description":"Models within this group: Claude Opus 5.5, Claude Sonnet 5.5",
        "buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":0.87},
          {"id":"3p-5h","window":"5h","remaining_fraction":0.81,"reset_time":"2026-09-12T13:00:00Z"}]}]}}}
        """
        let snapshot = try AntigravityStatusProbe.parseCLIUsageReport(Data(json.utf8)).toUsageSnapshot()
        let fixture = MenuBarLayoutRendererTests()
        let windows = try #require(snapshot.extraRateWindows)
        let data = fixture.data(provider: .antigravity, extraRateWindows: windows.map(MenuBarLayoutRenderExtra.init))
        let now = try Date("2026-09-12T12:00:00Z", strategy: .iso8601)
        let id = "antigravity-quota-summary-3p-5h"
        let clock = MenuBarLayoutToken.extraResetCountdown(id: id)
        let rendered = MenuBarLayoutRenderer().render(
            layout: MenuBarLayout(lines: [[self.tokens[0], self.tokens[2], self.tokens[3], clock]]),
            data: data,
            icon: nil,
            options: fixture.options(now: now, showUsed: false))
        let countdown = UsageFormatter.resetCountdownDescription(from: now.addingTimeInterval(3600), now: now)
        #expect(rendered.attributedTitle.string == "G 5h 90%\u{2009}C 5h 81%\u{2009}C W 87%\u{2009}\(countdown)")
        #expect(rendered.accessibilityLabel.contains("Claude 5-hour: \(countdown)"))
        #expect(clock.editorLabel(provider: .antigravity, snapshot: snapshot) == "Claude 5-hour: Resets in")
        #expect(MenuBarPercentWindowPreference.extra(id: id)
            .label(for: .antigravity, snapshot: snapshot) == "Claude 5-hour")
        CodexBarLocalizationOverride.$appLanguage.withValue("it") {
            #expect(self.tokens[3].editorLabel(provider: .antigravity, snapshot: snapshot) == "Claude settimanale %")
        }
    }

    @Test
    func `CLI session hides epoch countdown and weekly keeps fractional reset`() throws {
        let report = #"""
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[
          {"id":"gemini-5h","remaining_fraction":1,"window":"5h","reset_time":"1970-01-01T00:00:00Z"},
          {"id":"gemini-weekly","remaining_fraction":0.91,"window":"weekly","reset_time":"2026-09-19T11:59:59.250Z"}
        ]},{"name":"Claude and GPT models","buckets":[
          {"id":"3p-5h","remaining_fraction":1,"window":"5h","reset_time":"2026-09-12T17:00:00Z"},
          {"id":"3p-weekly","remaining_fraction":1,"window":"weekly","reset_time":"1970-01-01T00:00:00Z"}
        ]}]}}}
        """#
        let now = try Date("2026-09-12T12:00:00Z", strategy: .iso8601)
        let snapshot = try AntigravityStatusProbe.parseCLIUsageReport(Data(report.utf8)).toUsageSnapshot()
        let data = Self.store().menuBarLayoutRenderData(
            provider: .antigravity,
            snapshot: snapshot,
            iconKey: "antigravity",
            accountLabel: nil,
            costs: .init(today: nil, last30Days: nil, todayUSD: nil, last30DaysUSD: nil),
            now: now)
        let layout = MenuBarLayout(lines: [
            [.percent(window: .session), .separatorDot, .windowResetCountdown(window: .session)],
            [.percent(window: .weekly), .separatorDot, .windowResetCountdown(window: .weekly)],
        ])
        let rendered = MenuBarLayoutRenderer().render(
            layout: layout, data: data, icon: nil, options: MenuBarLayoutRendererTests().options(
                now: now,
                showUsed: false))
        #expect(rendered.attributedTitle.string == "5h 100%\u{2009}·\u{2009}–\nW 91%\u{2009}·\u{2009}in 7d")
    }

    @Test(arguments: [false, true])
    func `family tokens render independently and never borrow another quota`(showUsed: Bool) throws {
        let snapshot = try self.snapshot()
        let fixture = MenuBarLayoutRendererTests()
        let tokens = self.tokens
        let extras = (snapshot.extraRateWindows ?? []).map(MenuBarLayoutRenderExtra.init)
        let renderer = MenuBarLayoutRenderer()
        let rendered = renderer.render(
            layout: MenuBarLayout(lines: [tokens]),
            data: fixture.data(provider: .antigravity, extraRateWindows: extras),
            icon: nil,
            options: fixture.options(showUsed: showUsed))
        #expect(rendered.attributedTitle.string == (showUsed
                ? "G 5h 90%\u{2009}G W 20%\u{2009}C/G 5h 80%\u{2009}C/G W 60%"
                : "G 5h 10%\u{2009}G W 80%\u{2009}C/G 5h 20%\u{2009}C/G W 40%"))
        #expect(rendered.accessibilityLabel == (showUsed
                ? "Gemini 5-hour 90%, Gemini weekly 20%, Claude/GPT 5-hour 80%, Claude/GPT weekly 60%"
                : "Gemini 5-hour 10%, Gemini weekly 80%, Claude/GPT 5-hour 20%, Claude/GPT weekly 40%"))
        let missing = renderer.render(
            layout: MenuBarLayout(lines: [tokens]),
            data: fixture.data(provider: .antigravity, extraRateWindows: extras.filter {
                $0.id != "antigravity-quota-summary-gemini-weekly"
            }),
            icon: nil,
            options: fixture.options(showUsed: showUsed))
        #expect(missing.attributedTitle.string == (showUsed
                ? "G 5h 90%\u{2009}G W –\u{2009}C/G 5h 80%\u{2009}C/G W 60%"
                : "G 5h 10%\u{2009}G W –\u{2009}C/G 5h 20%\u{2009}C/G W 40%"))
        let otherProvider = renderer.render(
            layout: MenuBarLayout(lines: [[.lanePercent(lane: .primary)] + tokens]),
            data: fixture.data(provider: .claude, extraRateWindows: extras),
            icon: nil,
            options: fixture.options(showUsed: showUsed))
        #expect(otherProvider.attributedTitle.string == (showUsed ? "10%" : "90%"))
    }

    @Test
    func `family tags show only when both families share the menu bar`() throws {
        let fixture = MenuBarLayoutRendererTests()
        let extras = try (self.snapshot().extraRateWindows ?? []).map(MenuBarLayoutRenderExtra.init)
        func render(_ tokens: [MenuBarLayoutToken]) -> MenuBarLayoutRenderedTitle {
            MenuBarLayoutRenderer().render(
                layout: MenuBarLayout(lines: [tokens]),
                data: fixture.data(provider: .antigravity, extraRateWindows: extras),
                icon: nil,
                options: fixture.options(showUsed: false))
        }
        let gemini = render(Array(self.tokens.prefix(2)))
        #expect(gemini.attributedTitle.string == "5h 10%\u{2009}W 80%")
        #expect(gemini.accessibilityLabel.hasPrefix("Gemini 5-hour 10%, Gemini weekly 80%"))
        #expect(render(Array(self.tokens.suffix(2))).attributedTitle.string == "5h 20%\u{2009}W 40%")
        #expect(render([self.tokens[0], self.tokens[3]]).attributedTitle.string == "G 5h 10%\u{2009}C/G W 40%")
        CodexBarLocalizationOverride.$appLanguage.withValue("it") {
            #expect(render(Array(self.tokens.prefix(2))).attributedTitle.string == "5h 10%\u{2009}S 80%")
        }
    }

    @Test
    func `resolved percentages count across rows including the most constrained family`() throws {
        let fixture = MenuBarLayoutRendererTests()
        let data = try Self.store().menuBarLayoutRenderData(
            provider: .antigravity,
            snapshot: self.snapshot(),
            iconKey: "antigravity",
            accountLabel: nil,
            costs: MenuBarLayoutCostValues(today: nil, last30Days: nil, todayUSD: nil, last30DaysUSD: nil),
            now: fixture.now)
        let renderer = MenuBarLayoutRenderer()
        func render(_ token: MenuBarLayoutToken, conditionals: [MenuBarLayoutConditional] = []) -> String {
            renderer.render(
                layout: MenuBarLayout(lines: [[self.tokens[1]], [token]]),
                data: data,
                icon: nil,
                options: fixture.options(showUsed: false, conditionals: conditionals)).attributedTitle.string
        }
        #expect(render(.percent(window: .weekly)) == "G W 80%\nW 40%")
        #expect(render(.percent(window: .session)) == "W 80%\n5h 10%")
        #expect(render(.lanePercent(lane: .secondary)).hasPrefix("G W 80%"))
        var conditional = MenuBarLayoutConditional(clauses: [], thenToken: self.tokens[3], elseToken: .hidden)
        let token = MenuBarLayoutToken.conditional(id: conditional.id)
        #expect(render(token, conditionals: [conditional]) == "G W 80%\nC/G W 40%")
        conditional.clauses[0].predicate.threshold = 99
        #expect(render(token, conditionals: [conditional]) == "W 80%")
    }

    @Test
    func `named allowance labels follow the selected language`() throws {
        try CodexBarLocalizationOverride.$appLanguage.withValue("it") {
            let fixture = MenuBarLayoutRendererTests()
            let extras = try (self.snapshot().extraRateWindows ?? []).map(MenuBarLayoutRenderExtra.init)
            let rendered = MenuBarLayoutRenderer().render(
                layout: MenuBarLayout(lines: [self.tokens]),
                data: fixture.data(provider: .antigravity, extraRateWindows: extras),
                icon: nil,
                options: fixture.options(showUsed: false))
            #expect(rendered.attributedTitle.string == "G 5h 10%\u{2009}G S 80%\u{2009}C/G 5h 20%\u{2009}C/G S 40%")
            #expect(rendered
                .accessibilityLabel ==
                "Gemini 5 ore 10%, Gemini settimanale 80%, Claude/GPT 5 ore 20%, Claude/GPT settimanale 40%")
            #expect(self.tokens.map { $0.editorLabel(provider: .antigravity) } == [
                "Gemini 5 ore %", "Gemini settimanale %", "Claude/GPT 5 ore %", "Claude/GPT settimanale %",
            ])
        }
    }

    @Test
    func `synthetic family weekly before and after proof`() throws {
        guard let directory = ProcessInfo.processInfo.environment["CODEXBAR_WEEKLY_LAYOUT_PROOF_DIR"] else { return }
        let extras = try (self.snapshot().extraRateWindows ?? []).map(MenuBarLayoutRenderExtra.init)
        let fixture = MenuBarLayoutRendererTests()
        for after in [false, true] {
            let lines = after ? self.tokens.prefix(2).map { [$0] } : [[MenuBarLayoutToken.percent(window: .weekly)]]
            let rendered = MenuBarLayoutRenderer().render(
                layout: MenuBarLayout(lines: lines),
                data: fixture.data(provider: .antigravity, extraRateWindows: extras),
                icon: nil,
                options: fixture.options(showUsed: false))
            let image = NSImage(size: NSSize(width: 520, height: 130))
            image.lockFocus()
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 520, height: 130).fill()
            let caption = after ? "After: Gemini 5h / Gemini weekly" : "Before: most constrained weekly"
            ("Antigravity · Synthetic data\n" + caption as NSString).draw(
                at: NSPoint(x: 16, y: 86), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black,
                ])
            let transform = NSAffineTransform()
            transform.scale(by: 2)
            transform.concat()
            let text = NSMutableAttributedString(attributedString: rendered.attributedTitle)
            text.addAttribute(.foregroundColor, value: NSColor.black, range: NSRange(location: 0, length: text.length))
            text.draw(at: NSPoint(x: 8, y: 8))
            image.unlockFocus()
            let bitmap = try NSBitmapImageRep(data: #require(image.tiffRepresentation))
            let png = try #require(bitmap?.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: directory)
                .appendingPathComponent("antigravity-weekly-\(after ? "after" : "before").png"))
        }
    }

    private var tokens: [MenuBarLayoutToken] {
        [
            .extraPercent(id: "antigravity-quota-summary-gemini-5h"),
            .extraPercent(id: "antigravity-quota-summary-gemini-weekly"),
            .extraPercent(id: "antigravity-quota-summary-3p-5h"),
            .extraPercent(id: "antigravity-quota-summary-3p-weekly"),
        ]
    }

    private static func store() -> UsageStore {
        let settings = testSettingsStore(
            suiteName: "AntigravityWeeklyLayoutTests",
            userDefaults: InMemoryUserDefaults(),
            config: testConfigWithAllProvidersDisabled())
        settings.statusChecksEnabled = false
        return UsageStore(
            fetcher: UsageFetcher(environment: [:]),
            browserDetection: BrowserDetection(cacheTTL: 0),
            settings: settings,
            startupBehavior: .testing,
            environmentBase: [:])
    }

    private func snapshot() throws -> UsageSnapshot {
        let json = antigravityQuotaSummaryJSON(
            geminiSession: 0.1, geminiWeekly: 0.8, claudeSession: 0.2, claudeWeekly: 0.4)
        return try AntigravityStatusProbe.parseQuotaSummaryResponse(Data(json.utf8)).toUsageSnapshot()
    }
}
