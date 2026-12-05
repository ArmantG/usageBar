import AppIntents
import CodexBarCore
import SwiftUI
import WidgetKit

struct CodexBarSubscriptionOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: "CodexBarSubscriptionOverviewWidget",
            intent: SubscriptionOverviewIntent.self,
            provider: SubscriptionOverviewTimelineProvider())
        { entry in
            SubscriptionOverviewView(entry: entry)
        }
        .configurationDisplayName(Text(W("UsageBar Subscription Overview")))
        .description(Text(W("Remaining allowances for up to four saved subscriptions.")))
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct SubscriptionOverviewIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Subscription Overview"

    @Parameter(title: "First account") var first: SubscriptionAccountEntity?
    @Parameter(title: "Second account") var second: SubscriptionAccountEntity?
    @Parameter(title: "Third account") var third: SubscriptionAccountEntity?
    @Parameter(title: "Fourth account") var fourth: SubscriptionAccountEntity?

    var accountIDs: [String] {
        [self.first, self.second, self.third, self.fourth].compactMap { $0?.id }
    }
}

struct SubscriptionAccountEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Subscription Account")
    static let defaultQuery = SubscriptionAccountQuery()

    let id: String

    var displayRepresentation: DisplayRepresentation {
        guard let account = WidgetSnapshotStore.load()?.account(id: self.id) else {
            return DisplayRepresentation(title: "\(W("Unavailable account"))")
        }
        let provider = WidgetProviderName.displayName(for: account.provider)
        return DisplayRepresentation(title: "\(provider) — \(account.label)")
    }
}

struct SubscriptionAccountQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [SubscriptionAccountEntity] {
        identifiers.map(SubscriptionAccountEntity.init(id:))
    }

    func suggestedEntities() async throws -> [SubscriptionAccountEntity] {
        guard let snapshot = WidgetSnapshotStore.load() else { return [] }
        return snapshot.accounts.compactMap { account in
            snapshot.account(id: account.id) == nil ? nil : SubscriptionAccountEntity(id: account.id)
        }
    }
}

struct SubscriptionOverviewEntry: TimelineEntry {
    struct Slot: Identifiable {
        let id: String
        let account: WidgetSnapshot.AccountEntry?

        var usage: WidgetSnapshot.ProviderEntry? {
            guard let account, account.usage?.provider == account.provider else { return nil }
            return account.usage
        }
    }

    let date: Date
    let slots: [Slot]

    init(date: Date, snapshot: WidgetSnapshot, accountIDs: [String]) {
        self.date = date
        var seen = Set<String>()
        self.slots = accountIDs.prefix(4).compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return Slot(id: id, account: snapshot.account(id: id))
        }
    }
}

struct SubscriptionOverviewTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SubscriptionOverviewEntry {
        let now = Date()
        let preview = WidgetPreviewData.snapshot()
        let accounts = preview.entries.map { usage in
            WidgetSnapshot.AccountEntry(
                id: usage.provider.rawValue, provider: usage.provider, label: W("Personal"), usage: usage)
        }
        let snapshot = WidgetSnapshot(
            entries: [],
            accounts: accounts,
            enabledProviders: preview.enabledProviders,
            generatedAt: now)
        return SubscriptionOverviewEntry(date: now, snapshot: snapshot, accountIDs: snapshot.accounts.map(\.id))
    }

    func snapshot(for configuration: SubscriptionOverviewIntent, in context: Context) async
        -> SubscriptionOverviewEntry
    {
        if context.isPreview, configuration.accountIDs.isEmpty { return self.placeholder(in: context) }
        return Self.load(configuration)
    }

    func timeline(for configuration: SubscriptionOverviewIntent, in context: Context) async
        -> Timeline<SubscriptionOverviewEntry>
    {
        let entry = Self.load(configuration)
        return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(30 * 60)))
    }

    private static func load(_ configuration: SubscriptionOverviewIntent) -> SubscriptionOverviewEntry {
        SubscriptionOverviewEntry(
            date: Date(),
            snapshot: WidgetSnapshotStore.load() ?? WidgetPreviewData.emptySnapshot(),
            accountIDs: configuration.accountIDs)
    }
}

struct SubscriptionOverviewView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SubscriptionOverviewEntry

    var body: some View {
        SubscriptionOverviewTile(entry: self.entry, family: self.family)
            .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct SubscriptionOverviewTile: View {
    let entry: SubscriptionOverviewEntry
    let family: WidgetFamily

    var body: some View {
        Group {
            if self.entry.slots.isEmpty {
                WidgetEmptyState(message: W("Enable account widgets in UsageBar → Settings → Menu → Widgets. "
                        + "Then edit this widget to choose an account."))
            } else {
                let rows = self.entry.slots
                VStack(spacing: 5) {
                    self.gridRow(Array(rows.prefix(2)))
                    if rows.count > 2 {
                        WidgetSeparator()
                        self.gridRow(Array(rows.dropFirst(2)))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func gridRow(_ slots: [SubscriptionOverviewEntry.Slot]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(slots) { slot in
                self.account(slot)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private func account(_ slot: SubscriptionOverviewEntry.Slot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let account = slot.account {
                HStack(spacing: 4) {
                    if let provider = account.provider.firstPartyProvider {
                        ProviderMark(provider: provider, isSelected: true, size: 13)
                    }
                    Text(WidgetProviderName.displayName(for: account.provider))
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                    Text(account.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let usage = slot.usage {
                    self.quotas(usage, refreshFailed: account.refreshFailed == true)
                } else {
                    self.unavailable
                }
            } else {
                self.unavailable
            }
        }
    }

    private func quotas(_ usage: WidgetSnapshot.ProviderEntry, refreshFailed: Bool) -> some View {
        let lanes = WidgetTileLane.lanes(for: usage)
        let compact = self.family == .systemMedium
        let plan = WidgetTilePlan.make(lanes: lanes, maxSecondaryLanes: compact ? 0 : 3)
        let shown = (plan.hero.map { [$0] } ?? []) + plan.lanes
        return VStack(alignment: .leading, spacing: 2) {
            if shown.isEmpty {
                self.unavailable
            } else {
                HStack(spacing: 4) {
                    if refreshFailed || WidgetFreshness.isStale(usage.updatedAt, now: self.entry.date) {
                        Text(W("Stale")).font(.caption2.weight(.medium))
                    }
                    FreshnessLabel(updatedAt: usage.updatedAt)
                }
                ForEach(shown) { lane in
                    self.quota(lane, provider: usage.provider, showsReset: !compact)
                }
                if plan.overflowCount > 0 {
                    Text(W("+%@ more", String(plan.overflowCount)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func quota(_ lane: WidgetTileLane, provider: ProviderInstanceID, showsReset: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                Text(W(lane.title))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if let remaining = lane.remainingPercent, remaining.isFinite {
                    Text(WidgetFormat.percent(remaining)).monospacedDigit().fontWeight(.semibold)
                } else {
                    Text(W("Unavailable")).foregroundStyle(.secondary)
                }
            }
            .font(.caption2)
            if let remaining = lane.remainingPercent, remaining.isFinite {
                HStack(spacing: 4) {
                    QuotaBar(
                        percent: remaining,
                        color: WidgetColors.color(for: provider),
                        isLow: QuotaSeverity.isLow(remaining: remaining),
                        height: 3)
                    if showsReset, let date = lane.resetsAt, date > self.entry.date {
                        WidgetDateText.offset(date)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
            }
        }
    }

    private var unavailable: some View {
        Text(W("Account unavailable")).font(.caption2).foregroundStyle(.secondary)
    }
}

private enum WidgetProviderName {
    static func displayName(for provider: ProviderInstanceID) -> String {
        provider.firstPartyProvider.map { ProviderTitle.text(for: $0, size: .medium) }
            ?? provider.rawValue.capitalized
    }
}
