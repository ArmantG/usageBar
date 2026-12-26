import AppKit
import CodexBarCore
import Testing
@testable import CodexBar

@MainActor
@Suite(.serialized)
struct CodexBusinessSwitcherTests {
    @Test
    func `switcher keeps quota indicator visible for the selected provider`() {
        let view = ProviderSwitcherView(
            providers: [.codex, .claude],
            selected: .provider(.codex),
            includesOverview: false,
            width: 180,
            showsIcons: true,
            iconProvider: { _ in NSImage(size: NSSize(width: 16, height: 16)) },
            weeklyRemainingProvider: { _ in 50 },
            onSelect: { _ in })

        #expect(view._test_quotaIndicatorVisibility().allSatisfy { !$0.trackHidden && !$0.fillHidden })

        view.updateSelection(.provider(.claude))
        view.updateQuotaIndicators()

        #expect(view._test_quotaIndicatorVisibility().allSatisfy { !$0.trackHidden && !$0.fillHidden })
    }

    @Test
    func `codex switcher falls back to business monthly credit remaining`() throws {
        let suite = "CodexBusinessSwitcherTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let settings = SettingsStore(
            userDefaults: defaults,
            configStore: testConfigStore(suiteName: suite),
            zaiTokenStore: NoopZaiTokenStore(),
            syntheticTokenStore: NoopSyntheticTokenStore())
        settings.statusChecksEnabled = false
        settings.refreshFrequency = .manual
        settings.mergeIcons = true

        let registry = ProviderRegistry.shared
        if let metadata = registry.metadata[.codex] {
            settings.setProviderEnabled(provider: .codex, metadata: metadata, enabled: true)
        }

        let fetcher = UsageFetcher()
        let store = UsageStore(fetcher: fetcher, browserDetection: BrowserDetection(cacheTTL: 0), settings: settings)
        let controller = StatusItemController(
            store: store,
            settings: settings,
            account: fetcher.loadAccountInfo(),
            updater: DisabledUpdaterController(),
            preferencesSelection: PreferencesSelection(),
            statusBar: .system)
        defer { controller.releaseStatusItemsForTesting() }

        let now = Date()
        store._setSnapshotForTesting(nil, provider: .codex)
        store.credits = CreditsSnapshot(
            remaining: 0,
            events: [],
            updatedAt: now,
            codexCreditLimit: CodexCreditLimitSnapshot(
                used: 27,
                limit: 100,
                remainingPercent: 73,
                resetsAt: nil,
                updatedAt: now))

        #expect(controller.switcherWeeklyRemaining(for: .codex) == 73)

        settings.usageBarsShowUsed = true
        #expect(controller.switcherWeeklyRemaining(for: .codex) == 27)

        settings.usageBarsShowUsed = false
        store._setSnapshotForTesting(
            UsageSnapshot(
                primary: RateWindow(
                    usedPercent: 12,
                    windowMinutes: 300,
                    resetsAt: now.addingTimeInterval(3600),
                    resetDescription: nil),
                secondary: nil,
                updatedAt: now),
            provider: .codex)

        #expect(controller.switcherWeeklyRemaining(for: .codex) == 88)
    }

    @Test
    func `antigravity multi account switcher combines gemini five hour remaining across accounts`() throws {
        let suite = "AntigravityMultiAccountSwitcherTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let settings = SettingsStore(
            userDefaults: defaults,
            configStore: testConfigStore(suiteName: suite),
            zaiTokenStore: NoopZaiTokenStore(),
            syntheticTokenStore: NoopSyntheticTokenStore())
        settings.statusChecksEnabled = false
        settings.refreshFrequency = .manual
        settings.mergeIcons = true

        let registry = ProviderRegistry.shared
        if let metadata = registry.metadata[.antigravity] {
            settings.setProviderEnabled(provider: .antigravity, metadata: metadata, enabled: true)
        }
        settings.addTokenAccount(
            provider: .antigravity,
            label: "primary@example.test",
            token: #"{"access_token":"a","refresh_token":"ra"}"#)
        settings.addTokenAccount(
            provider: .antigravity,
            label: "secondary@example.test",
            token: #"{"access_token":"b","refresh_token":"rb"}"#)
        settings.setActiveTokenAccountIndex(0, for: .antigravity)

        let accounts = settings.tokenAccounts(for: .antigravity)
        #expect(accounts.count == 2)

        let fetcher = UsageFetcher()
        let store = UsageStore(fetcher: fetcher, browserDetection: BrowserDetection(cacheTTL: 0), settings: settings)
        let controller = StatusItemController(
            store: store,
            settings: settings,
            account: fetcher.loadAccountInfo(),
            updater: DisabledUpdaterController(),
            preferencesSelection: PreferencesSelection(),
            statusBar: .system)
        defer { controller.releaseStatusItemsForTesting() }

        let now = Date()
        let firstSnapshot = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-5h",
                    title: "Gemini 5-hour",
                    window: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-weekly",
                    title: "Gemini weekly",
                    window: RateWindow(usedPercent: 27, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-3p-5h",
                    title: "Claude 5-hour",
                    window: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil),
                    usageKnown: false),
                NamedRateWindow(
                    id: "antigravity-quota-summary-3p-weekly",
                    title: "Claude weekly",
                    window: RateWindow(usedPercent: 100, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
            ],
            updatedAt: now)
        let secondSnapshot = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-5h",
                    title: "Gemini 5-hour",
                    window: RateWindow(usedPercent: 2, windowMinutes: 300, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-weekly",
                    title: "Gemini weekly",
                    window: RateWindow(usedPercent: 40, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-3p-5h",
                    title: "Claude 5-hour",
                    window: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-3p-weekly",
                    title: "Claude weekly",
                    window: RateWindow(usedPercent: 0, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
            ],
            updatedAt: now)

        store.cacheTokenAccountSnapshot(
            provider: .antigravity,
            account: accounts[0],
            snapshot: firstSnapshot,
            sourceLabel: "oauth")
        store.cacheTokenAccountSnapshot(
            provider: .antigravity,
            account: accounts[1],
            snapshot: secondSnapshot,
            sourceLabel: "oauth")
        store._setSnapshotForTesting(firstSnapshot, provider: .antigravity)

        #expect(controller.switcherWeeklyRemaining(for: .antigravity) == 99)

        settings.usageBarsShowUsed = true
        #expect(controller.switcherWeeklyRemaining(for: .antigravity) == 1)

        // When Account 1 exhausts Gemini weekly while Account 2 stays at 100% 5-hour remaining, combined is 50%.
        settings.usageBarsShowUsed = false
        let exhaustedFirst = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-5h",
                    title: "Gemini 5-hour",
                    window: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-weekly",
                    title: "Gemini weekly",
                    window: RateWindow(usedPercent: 100, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
            ],
            updatedAt: now)
        let fullSecond = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-5h",
                    title: "Gemini 5-hour",
                    window: RateWindow(usedPercent: 0, windowMinutes: 300, resetsAt: nil, resetDescription: nil)),
                NamedRateWindow(
                    id: "antigravity-quota-summary-gemini-weekly",
                    title: "Gemini weekly",
                    window: RateWindow(usedPercent: 20, windowMinutes: 10080, resetsAt: nil, resetDescription: nil)),
            ],
            updatedAt: now)
        store.cacheTokenAccountSnapshot(
            provider: .antigravity,
            account: accounts[0],
            snapshot: exhaustedFirst,
            sourceLabel: "oauth")
        store.cacheTokenAccountSnapshot(
            provider: .antigravity,
            account: accounts[1],
            snapshot: fullSecond,
            sourceLabel: "oauth")
        store._setSnapshotForTesting(exhaustedFirst, provider: .antigravity)

        #expect(controller.switcherWeeklyRemaining(for: .antigravity) == 50)
    }
}
