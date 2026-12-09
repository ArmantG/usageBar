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
    let usageBarsShowUsed: Bool

    init(date: Date, snapshot: WidgetSnapshot, accountIDs: [String]) {
        self.date = date
        self.usageBarsShowUsed = snapshot.usageBarsShowUsed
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
        return Self.load(configuration, now: Date())
    }

    func timeline(for configuration: SubscriptionOverviewIntent, in context: Context) async
        -> Timeline<SubscriptionOverviewEntry>
    {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load() ?? WidgetPreviewData.emptySnapshot()
        // Emit 5-minute ticks over the next 30 minutes so compact reset countdowns stay fresh between refreshes.
        let entries = stride(from: 0, through: 25, by: 5).map { minutes in
            SubscriptionOverviewEntry(
                date: now.addingTimeInterval(Double(minutes) * 60),
                snapshot: snapshot,
                accountIDs: configuration.accountIDs)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60)))
    }

    private static func load(_ configuration: SubscriptionOverviewIntent, now: Date) -> SubscriptionOverviewEntry {
        SubscriptionOverviewEntry(
            date: now,
            snapshot: WidgetSnapshotStore.load() ?? WidgetPreviewData.emptySnapshot(),
            accountIDs: configuration.accountIDs)
    }
}

// MARK: - Presentation helpers

enum SubscriptionOverviewPresentation {
    enum Severity: Equatable {
        case low
        case caution
        case healthy
        case unavailable
    }

    struct LaneList: Equatable {
        let lanes: [WidgetTileLane]
        let overflowCount: Int
    }

    static let cautionThreshold: Double = 25

    static func maxLanes(family: WidgetFamily, slotCount: Int) -> Int {
        switch family {
        case .systemMedium:
            slotCount <= 2 ? 4 : 2
        default:
            4
        }
    }

    /// Keeps each provider's natural semantic order (e.g. Session then Weekly, Gemini then Claude/GPT)
    /// so sibling accounts align left-to-right instead of jumping around as percentages change.
    static func orderedLanes(for usage: WidgetSnapshot.ProviderEntry, maxLanes: Int) -> LaneList {
        let all = WidgetTileLane.lanes(for: usage)
        let cap = max(0, maxLanes)
        let shown = Array(all.prefix(cap))
        return LaneList(lanes: shown, overflowCount: max(0, all.count - shown.count))
    }

    static func severity(remaining: Double?) -> Severity {
        guard let remaining, remaining.isFinite else { return .unavailable }
        if QuotaSeverity.isLow(remaining: remaining) { return .low }
        if remaining <= self.cautionThreshold { return .caution }
        return .healthy
    }

    static func compactTitle(for title: String, dense: Bool) -> String {
        guard dense else { return title }
        switch title {
        case "Gemini 5-hour":
            return "Gemini 5h"
        case "Gemini weekly":
            return "Gemini wk"
        case "Gemini quota":
            return "Gemini"
        case "Claude/GPT 5-hour":
            return "Claude 5h"
        case "Claude/GPT weekly":
            return "Claude wk"
        default:
            return title
        }
    }

    static func compactReset(until date: Date?, now: Date) -> String? {
        guard let date else { return nil }
        let seconds = Int(date.timeIntervalSince(now))
        guard seconds > 0 else { return nil }
        let minutes = seconds / 60
        if minutes < 1 { return "<1m" }
        let days = minutes / (24 * 60)
        let hours = (minutes % (24 * 60)) / 60
        let mins = minutes % 60
        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
        }
        return "\(mins)m"
    }
}

// MARK: - Views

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

    private var maxLanes: Int {
        SubscriptionOverviewPresentation.maxLanes(family: self.family, slotCount: self.entry.slots.count)
    }

    private var oldestUpdatedAt: Date? {
        self.entry.slots.compactMap { $0.usage?.updatedAt }.min()
    }

    var body: some View {
        Group {
            if self.entry.slots.isEmpty {
                WidgetEmptyState(message: W("Enable account widgets in UsageBar → Settings → Menu → Widgets. "
                        + "Then edit this widget to choose an account."))
            } else {
                let slots = self.entry.slots
                let firstRow = Array(slots.prefix(2))
                let secondRow = Array(slots.dropFirst(2))
                let isTwoUpMedium = self.family == .systemMedium && secondRow.isEmpty
                VStack(spacing: secondRow.isEmpty ? 6 : 8) {
                    self.gridRow(firstRow, expandsVertically: isTwoUpMedium)
                    if !secondRow.isEmpty {
                        WidgetSeparator()
                        self.gridRow(secondRow, expandsVertically: false)
                    }
                    Spacer(minLength: 0)
                    if let updatedAt = self.oldestUpdatedAt {
                        self.footer(updatedAt: updatedAt)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func gridRow(_ slots: [SubscriptionOverviewEntry.Slot], expandsVertically: Bool) -> some View {
        let maxRowLanes = slots.compactMap(\.usage).map {
            SubscriptionOverviewPresentation.orderedLanes(for: $0, maxLanes: self.maxLanes).lanes.count
        }.max() ?? 0
        let roomy = maxRowLanes <= 2 && (self.family == .systemLarge || self.entry.slots.count <= 2)
        return HStack(alignment: .top, spacing: 10) {
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(WidgetLayout.separatorOpacity))
                        .frame(width: 1)
                        .padding(.vertical, 2)
                }
                self.account(slot, roomy: roomy)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: expandsVertically ? .infinity : nil,
                        alignment: .topLeading)
            }
        }
    }

    private func account(_ slot: SubscriptionOverviewEntry.Slot, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 7 : 4) {
            if let account = slot.account {
                self.accountHeader(account: account, usage: slot.usage)
                if let usage = slot.usage {
                    self.quotas(usage, roomy: roomy)
                } else {
                    self.unavailable
                }
            } else {
                self.unavailable
            }
        }
    }

    private func accountHeader(
        account: WidgetSnapshot.AccountEntry,
        usage: WidgetSnapshot.ProviderEntry?) -> some View
    {
        let isStale = account.refreshFailed == true
            || (usage.map { WidgetFreshness.isStale($0.updatedAt, now: self.entry.date) } ?? false)
        return HStack(spacing: 4) {
            if let provider = account.provider.firstPartyProvider {
                ProviderMark(provider: provider, isSelected: true, size: 14)
            }
            Text(WidgetProviderName.displayName(for: account.provider))
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
            Text(account.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if isStale {
                Text(W("Stale"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
    }

    private func quotas(_ usage: WidgetSnapshot.ProviderEntry, roomy: Bool) -> some View {
        let list = SubscriptionOverviewPresentation.orderedLanes(for: usage, maxLanes: self.maxLanes)
        let dense = list.lanes.count >= 3
        return VStack(alignment: .leading, spacing: roomy ? 8 : 4) {
            if list.lanes.isEmpty {
                self.unavailable
            } else {
                ForEach(list.lanes) { lane in
                    self.quotaRow(lane, provider: usage.provider, roomy: roomy, dense: dense)
                }
                if list.overflowCount > 0 {
                    Text(W("+%@ more", String(list.overflowCount)))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func quotaRow(
        _ lane: WidgetTileLane,
        provider: ProviderInstanceID,
        roomy: Bool,
        dense: Bool) -> some View
    {
        let remaining = lane.remainingPercent.flatMap { $0.isFinite ? $0 : nil }
        let displayed = WidgetUsageDisplay.percent(fromRemaining: remaining, showUsed: self.entry.usageBarsShowUsed)
        let severity = SubscriptionOverviewPresentation.severity(remaining: remaining)
        let resetText = SubscriptionOverviewPresentation.compactReset(until: lane.resetsAt, now: self.entry.date)
        let label = SubscriptionOverviewPresentation.compactTitle(for: lane.title, dense: dense)
        let barColor = self.barColor(for: severity, provider: provider)
        let valueColor = self.valueColor(for: severity)
        // Use whole-point bar heights so Retina pixel rounding never makes sibling tracks appear unequal.
        let barHeight: CGFloat = roomy ? 5 : 4

        return VStack(alignment: .leading, spacing: roomy ? 3 : 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(W(label))
                    .font(.system(size: roomy ? 12 : 11, weight: .medium))
                    .foregroundStyle(severity == .unavailable ? .secondary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if !roomy, let resetText {
                    Text(resetText)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if let displayed {
                    Text(WidgetFormat.percent(displayed))
                        .font(.system(size: roomy ? 12 : 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                } else {
                    Text("—")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if let displayed {
                QuotaBar(
                    percent: displayed,
                    color: barColor,
                    isLow: severity == .low,
                    height: barHeight)
            } else {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: barHeight)
            }
            if roomy, let resetText {
                Text(W("Resets in %@", resetText))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func footer(updatedAt: Date) -> some View {
        HStack(spacing: 3) {
            Spacer(minLength: 0)
            Image(systemName: "clock")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            FreshnessLabel(updatedAt: updatedAt)
        }
        .opacity(0.8)
    }

    private func valueColor(for severity: SubscriptionOverviewPresentation.Severity) -> Color {
        switch severity {
        case .low:
            .red
        case .caution:
            .orange
        case .healthy:
            .primary
        case .unavailable:
            .secondary
        }
    }

    private func barColor(
        for severity: SubscriptionOverviewPresentation.Severity,
        provider: ProviderInstanceID) -> Color
    {
        switch severity {
        case .low:
            .red
        case .caution:
            .orange
        case .healthy:
            WidgetColors.color(for: provider)
        case .unavailable:
            .secondary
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
