import CodexBarCore
import Foundation
import Testing
@testable import CodexBarWidget

struct SubscriptionOverviewWidgetTests {
    @Test
    func `four cross-provider pins keep configuration order and fail closed`() {
        let date = Date(timeIntervalSince1970: 1_782_000_000)
        let accounts: [WidgetSnapshot.AccountEntry] = [
            .init(id: "codex-main", provider: .codex, label: "Main", usage: nil),
            .init(id: "codex-other", provider: .codex, label: "Other", usage: nil),
            .init(id: "google-main", provider: .antigravity, label: "Main", usage: nil),
            .init(id: "google-other", provider: .antigravity, label: "Other", usage: .init(
                provider: .antigravity, updatedAt: date, primary: nil, secondary: nil)),
        ]
        let enabled: [ProviderInstanceID] = [.codex, .antigravity]
        let pins = ["google-other", "codex-main", "google-main", "codex-other"]
        let snapshot = WidgetSnapshot(entries: [], accounts: accounts, enabledProviders: enabled, generatedAt: date)
        let entry = SubscriptionOverviewEntry(date: date, snapshot: snapshot, accountIDs: pins)
        #expect(entry.slots.map(\.id) == pins)
        #expect(entry.slots.compactMap { $0.account?.provider } == [.antigravity, .codex, .antigravity, .codex])
        #expect(entry.slots.first?.usage?.updatedAt == date)

        let legacy = WidgetSnapshot(entries: [], enabledProviders: enabled, generatedAt: date)
        let missing = SubscriptionOverviewEntry(date: date, snapshot: legacy, accountIDs: pins)
        #expect(missing.slots.allSatisfy { $0.account == nil && $0.usage == nil })
        let ambiguous = WidgetSnapshot(
            entries: [],
            accounts: accounts + [.init(id: "google-other", provider: .codex, label: "Wrong", usage: nil)],
            enabledProviders: enabled,
            generatedAt: date)
        let rejected = SubscriptionOverviewEntry(date: date, snapshot: ambiguous, accountIDs: pins)
        #expect(rejected.slots.first?.account == nil)
        #expect(rejected.slots.dropFirst().allSatisfy { $0.account != nil })
    }

    @Test
    func `overview preserves natural lane order and supports two-account medium cards`() {
        let now = Date(timeIntervalSince1970: 1_782_000_000)
        let usage = WidgetSnapshot.ProviderEntry(
            provider: .codex,
            updatedAt: now,
            primary: RateWindow(
                usedPercent: 66,
                windowMinutes: 300,
                resetsAt: now.addingTimeInterval(1800),
                resetDescription: nil),
            secondary: RateWindow(
                usedPercent: 100,
                windowMinutes: 10080,
                resetsAt: now.addingTimeInterval(4 * 86400 + 3600),
                resetDescription: nil))

        let list = SubscriptionOverviewPresentation.orderedLanes(
            for: usage,
            maxLanes: SubscriptionOverviewPresentation.maxLanes(family: .systemMedium, slotCount: 2))
        #expect(list.lanes.map(\.title) == ["Session", "Weekly"])
        #expect(list.overflowCount == 0)
        #expect(SubscriptionOverviewPresentation.maxLanes(family: .systemMedium, slotCount: 4) == 2)
        #expect(SubscriptionOverviewPresentation.maxLanes(family: .systemLarge, slotCount: 4) == 4)
    }

    @Test
    func `compact resets, short titles, and severity thresholds format predictably`() {
        let now = Date(timeIntervalSince1970: 1_782_000_000)
        #expect(SubscriptionOverviewPresentation.compactReset(
            until: now.addingTimeInterval(4 * 86400 + 3600),
            now: now) == "4d 1h")
        #expect(SubscriptionOverviewPresentation.compactReset(
            until: now.addingTimeInterval(11 * 3600 + 27 * 60),
            now: now) == "11h 27m")
        #expect(SubscriptionOverviewPresentation
            .compactReset(until: now.addingTimeInterval(30 * 60), now: now) == "30m")
        #expect(SubscriptionOverviewPresentation.compactReset(until: now.addingTimeInterval(20), now: now) == "<1m")
        #expect(SubscriptionOverviewPresentation.compactReset(until: now.addingTimeInterval(-10), now: now) == nil)

        #expect(SubscriptionOverviewPresentation.compactTitle(for: "Gemini 5-hour", dense: true) == "Gemini 5h")
        #expect(SubscriptionOverviewPresentation.compactTitle(for: "Claude/GPT weekly", dense: true) == "Claude wk")
        #expect(SubscriptionOverviewPresentation.compactTitle(for: "Gemini 5-hour", dense: false) == "Gemini 5-hour")

        #expect(SubscriptionOverviewPresentation.severity(remaining: 0) == .low)
        #expect(SubscriptionOverviewPresentation.severity(remaining: 10) == .low)
        #expect(SubscriptionOverviewPresentation.severity(remaining: 20) == .caution)
        #expect(SubscriptionOverviewPresentation.severity(remaining: 50) == .healthy)
        #expect(SubscriptionOverviewPresentation.severity(remaining: nil) == .unavailable)
    }
}
