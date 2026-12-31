import CodexBarCore
import SwiftUI

struct OverviewUpcomingResetsSummary: Equatable, Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        let id: String
        let provider: UsageProvider
        let providerName: String
        let accountLabel: String?
        let windowLabel: String
        let resetsAt: Date
        let remainingPercent: Double
        let isImminent: Bool

        var isExhausted: Bool {
            self.remainingPercent <= 0
        }

        func badgeText(now: Date) -> String {
            let duration = UsageFormatter.resetCountdownDuration(from: self.resetsAt, now: now)
            return self.isExhausted ? "× \(duration)" : duration
        }

        fileprivate static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.isExhausted != rhs.isExhausted { return lhs.isExhausted }
            return lhs.resetsAt < rhs.resetsAt
        }
    }

    let entries: [Entry]
    let now: Date

    @MainActor
    static func build(
        rows: [MergedOverviewRow],
        store: UsageStore,
        now: Date = .init(),
        maxEntries: Int = 4,
        claudeSwapInspectedAccountID: ProviderAccountIdentity? = nil) -> Self?
    {
        guard maxEntries > 0, now.timeIntervalSinceReferenceDate.isFinite else { return nil }
        var tokenSnapshots: [UsageProvider: [TokenAccountUsageSnapshot]] = [:]
        var entries: [Entry] = []
        for row in rows {
            guard let provider = row.provider.firstPartyProvider else { continue }
            let snapshot: UsageSnapshot?
            if let swap = store.claudeSwapMenuDisplay(
                for: provider, inspectedAccountID: claudeSwapInspectedAccountID),
                row.accountID != nil || swap.displayedAccount != nil
            {
                if let id = row.accountID {
                    snapshot = swap.accounts.first { $0.id.source + ":" + $0.id.opaqueID == id }?.snapshot
                } else {
                    snapshot = swap.displayedAccount?.snapshot
                }
            } else if let id = row.accountID {
                // An account row must never inherit another account's live reading.
                if provider == .codex,
                   let account = store.settings.codexVisibleAccountProjectionForMenuDisplay?.visibleAccounts
                       .first(where: { $0.id == id })
                {
                    snapshot = store.codexAccountSnapshots.first {
                        $0.id == id && UsageStore.codexPriorSnapshotAccountMatches($0.account, account: account)
                    }?.snapshot
                } else {
                    if tokenSnapshots[provider] == nil {
                        tokenSnapshots[provider] = store.validTokenAccountSnapshots(
                            provider: provider, accounts: store.settings.tokenAccounts(for: provider))
                    }
                    snapshot = tokenSnapshots[provider]?.first { $0.id.uuidString == id }?.snapshot
                }
            } else {
                snapshot = store.snapshot(for: row.provider)
            }

            guard let snapshot else { continue }
            let name = store.metadata(for: provider).displayName
            // Row labels already reflect privacy settings and any safe account aliases.
            let label = row.accountID == nil ? nil : row.model?.email
            let labels = MenuBarLayoutLaneLabels(provider: provider, snapshot: snapshot)
            var windows: [(String, RateWindow?)] = [
                (labels.primary, snapshot.primary),
                (labels.secondary, snapshot.secondary),
                (labels.tertiary, snapshot.tertiary),
            ]
            for extra in snapshot.extraRateWindows ?? [] where extra.usageKnown {
                windows.append((extra.title, extra.window))
            }
            let candidates = windows.compactMap { title, window -> Entry? in
                guard let window = window?.measured, window.usedPercent.isFinite,
                      let reset = window.resetsAt, reset.timeIntervalSinceReferenceDate.isFinite,
                      reset > now else { return nil }
                return Entry(
                    id: row.id,
                    provider: provider,
                    providerName: name,
                    accountLabel: label,
                    windowLabel: window.title ?? title,
                    resetsAt: reset,
                    remainingPercent: min(100, window.remainingPercent),
                    isImminent: reset.timeIntervalSince(now) <= 3600)
            }
            if let next = candidates.min(by: Entry.precedes) {
                entries.append(next)
            }
        }

        // Select the best window before deduplicating so a depleted pool wins over its session alias.
        var accounts = Set<String>()
        var unique: [Entry] = []
        for entry in entries.sorted(by: Entry.precedes) {
            guard accounts.insert(entry.id).inserted else { continue }
            unique.append(entry)
            if unique.count == maxEntries { break }
        }
        return unique.isEmpty ? nil : Self(entries: unique, now: now)
    }
}

struct OverviewUpcomingResetsStripView: View {
    let summary: OverviewUpcomingResetsSummary
    let width: CGFloat

    var body: some View {
        MenuBarLayoutChipFlowLayout(spacing: 5) {
            Text(L("Next resets"))
                .textCase(.uppercase)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.trailing, 2)
            ForEach(self.summary.entries) { entry in
                self.chip(entry)
            }
        }
        .padding(.horizontal, UsageMenuCardLayout.horizontalPadding)
        .padding(.vertical, 5)
        .frame(width: self.width, alignment: .leading)
    }

    private func chip(_ entry: OverviewUpcomingResetsSummary.Entry) -> some View {
        let accent = ProviderAccentPalette.color(for: entry.provider)
        let tint: Color = entry.isExhausted ? .red : entry.isImminent ? .orange : .secondary
        let label = [entry.providerName, entry.accountLabel, entry.windowLabel]
            .compactMap { $0 }.joined(separator: " · ")
        let countdown = UsageFormatter.resetCountdownDescription(from: entry.resetsAt, now: self.summary.now)
        let status = entry.isExhausted ? L("Exhausted, resets %@", countdown) : L("Resets %@", countdown)
        return HStack(spacing: 4) {
            Circle()
                .fill(Color(red: accent.red, green: accent.green, blue: accent.blue))
                .frame(width: 6, height: 6)
            Text(entry.accountLabel ?? entry.providerName)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 78)
            Text(entry.badgeText(now: self.summary.now))
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(tint)
                .fixedSize()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(tint.opacity(0.11), in: Capsule())
        .help("\(label) · \(status)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(status)
    }
}
