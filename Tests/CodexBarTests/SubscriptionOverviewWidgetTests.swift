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
}
