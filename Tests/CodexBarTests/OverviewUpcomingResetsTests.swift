import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

@MainActor
struct OverviewUpcomingResetsTests {
    private let now = Date(timeIntervalSince1970: 1_752_768_000)

    @Test
    func `exhausted pools precede earlier ordinary resets and remaining providers sort chronologically`() throws {
        let store = self.store()
        store.snapshots[.codex] = UsageSnapshot(
            primary: self.window(15), secondary: self.window(10), updatedAt: self.now)
        store.snapshots[.claude] = UsageSnapshot(
            primary: self.window(60), secondary: self.window(-1, used: 100), updatedAt: self.now)
        store.snapshots[.antigravity] = UsageSnapshot(
            primary: self.window(5), secondary: nil,
            extraRateWindows: [
                NamedRateWindow(
                    id: "unavailable", title: "Unknown", window: self.window(1, used: 100), usageKnown: false),
                NamedRateWindow(id: "claude", title: "Claude pool", window: self.window(45, used: 100)),
            ],
            updatedAt: self.now)
        let rows = [self.row(.claude), self.row(.codex), self.row(.antigravity), self.row(.codex)]
        let summary = try #require(OverviewUpcomingResetsSummary.build(rows: rows, store: store, now: self.now))
        #expect(summary.entries.map(\.provider) == [.antigravity, .codex, .claude])
        #expect(summary.entries.map { $0.badgeText(now: self.now) } == ["× 45m", "10m", "1h"])
        #expect(summary.entries.first?.windowLabel == "Claude pool")
        let imminent = summary.entries.map(\.isImminent)
        #expect(imminent == [true, true, true])
        #expect(OverviewUpcomingResetsSummary.build(
            rows: rows, store: store, now: self.now, maxEntries: 2)?.entries.count == 2)
    }

    @Test
    func `distinct private token rows share deadlines without inheriting a missing accounts live data`() throws {
        let store = self.store()
        store.settings.mergedOverviewAllAccounts = true
        store.settings.hidePersonalInfo = true
        for label in ["Main", "second@example.invalid", "Missing"] {
            store.settings.addTokenAccount(provider: .antigravity, label: label, token: "fixture-\(label)")
        }
        let accounts = store.settings.tokenAccounts(for: .antigravity)
        let snapshot = UsageSnapshot(primary: self.window(134), secondary: self.window(134), updatedAt: self.now)
        store.snapshots[.antigravity] = snapshot
        store.accountSnapshots[.antigravity] = accounts.prefix(2).map { account in
            TokenAccountUsageSnapshot(
                account: account,
                snapshot: snapshot,
                error: nil,
                sourceLabel: "Fixture",
                cacheKey: store.tokenAccountSnapshotCacheKey(provider: .antigravity, account: account))
        }
        let rows = store.mergedOverviewRows(for: [.antigravity], now: self.now)
        let summary = try #require(OverviewUpcomingResetsSummary.build(rows: rows, store: store, now: self.now))
        #expect(summary.entries.compactMap(\.accountLabel) == ["Main", "Account 2"])
        #expect(Set(summary.entries.map(\.id)).count == 2)
        #expect(summary.entries.first?.badgeText(now: self.now) == "2h 14m")
        #expect(summary.entries.map(\.isImminent) == [false, false])
    }

    @Test
    func `past resets placeholders and unknown usage do not produce a strip`() {
        let store = self.store()
        store.snapshots[.codex] = UsageSnapshot(
            primary: self.window(0), secondary: self.window(5, used: .nan),
            tertiary: RateWindow(
                usedPercent: 0, windowMinutes: 300, resetsAt: self.now.addingTimeInterval(60),
                resetDescription: nil, isSyntheticPlaceholder: true),
            updatedAt: self.now)
        #expect(OverviewUpcomingResetsSummary.build(rows: [self.row(.codex)], store: store, now: self.now) == nil)
    }

    private func store() -> UsageStore {
        let settings = ProviderUsageItemVisibilityTests.settings(
            defaults: InMemoryUserDefaults(),
            configStore: testConfigStore(suiteName: "OverviewUpcomingResetsTests-\(UUID().uuidString)"))
        return UsageStore(
            fetcher: UsageFetcher(),
            browserDetection: BrowserDetection(cacheTTL: 0),
            settings: settings,
            startupBehavior: .testing)
    }

    private func window(_ minutes: Double, used: Double = 30) -> RateWindow {
        RateWindow(
            usedPercent: used, windowMinutes: 300,
            resetsAt: self.now.addingTimeInterval(minutes * 60), resetDescription: nil)
    }

    private func row(_ provider: UsageProvider) -> MergedOverviewRow {
        MergedOverviewRow(provider: provider.instanceID, accountID: nil, model: nil, weeklyResetAt: nil)
    }
}
