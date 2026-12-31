import CodexBarCore
import Foundation
import Observation

enum UsageAnalyticsTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case projects
    case models
    case sessions

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .overview: L("Overview & Glide Paths")
        case .projects: L("Projects")
        case .models: L("Models & Tokens")
        case .sessions: L("Sessions & Subagents")
        }
    }

    var systemImage: String {
        switch self {
        case .overview: "chart.xyaxis.line"
        case .projects: "folder"
        case .models: "cpu"
        case .sessions: "point.3.connected.trianglepath.dotted"
        }
    }
}

struct UsageAnalyticsTokenMixSlice: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case input
        case output
        case cacheRead
        case cacheCreation
        case reasoning
    }

    let kind: Kind
    let label: String
    let tokens: Int
    /// Share of primary I/O tokens (`input` + `output`) for mutually exclusive bar display;
    /// `nil` for overlapping accounting facets (`cacheRead`, `cacheCreation`, `reasoning`).
    let primaryIOShare: Double?

    var id: Kind {
        self.kind
    }
}

struct UsageAnalyticsSessionSummary: Identifiable, Equatable, Sendable {
    let id: String
    let sessionID: String
    let title: String
    let provider: ProviderInstanceID
    let providerName: String
    let projectName: String?
    let modelName: String?
    let lastActivity: Date
    let totalTokens: Int?
    let totalCost: Double?
    let isLive: Bool
    let isActiveLive: Bool
    let isSubagent: Bool
    let sourceTag: String?
    let toolActivitySource: SessionToolActivitySource?
}

struct UsageAnalyticsKPIData: Equatable, Sendable {
    let totalSpendText: String
    let totalTokensText: String
    let accountsReadyText: String
    let exhaustedCount: Int
    let soonestResetTitle: String?
    let soonestResetCountdown: String?
    let liveSessionsCount: Int
}

struct UsageAnalyticsScrubReadout: Equatable, Sendable {
    struct BreakdownRow: Equatable, Sendable {
        let name: String
        let costText: String
    }

    let title: String
    let costText: String
    let tokensText: String?
    let providerBreakdown: [BreakdownRow]
}

@MainActor
@Observable
final class UsageAnalyticsModel {
    let store: UsageStore
    let settings: SettingsStore
    let agentSessions: AgentSessionsStore

    var selectedTab: UsageAnalyticsTab = .overview
    var selectedProviderFilter: ProviderInstanceID?
    var selectedCurrencyCode: String?
    var searchQuery: String = ""
    var showIndependentChats = false
    var showSubagentsOnly = false
    var scrubbedDay: Date?
    var scrubbedHour: Date?

    init(
        store: UsageStore,
        settings: SettingsStore,
        agentSessions: AgentSessionsStore)
    {
        self.store = store
        self.settings = settings
        self.agentSessions = agentSessions
    }

    var controller: SpendDashboardController {
        self.store.sharedSpendDashboardController()
    }

    var configuration: SpendDashboardConfiguration {
        SpendDashboardSource.configuration(settings: self.settings, store: self.store)
    }

    var currencyGroups: [SpendDashboardModel.CurrencyGroup] {
        self.controller.model.groups
    }

    var activeCurrencyGroup: SpendDashboardModel.CurrencyGroup? {
        let groups = self.currencyGroups
        if let explicit = self.selectedCurrencyCode,
           let match = groups.first(where: { $0.currencyCode == explicit })
        {
            return match
        }
        let preferred = self.settings.preferredCurrencyCode
        if preferred != "auto", let match = groups.first(where: { $0.currencyCode == preferred }) {
            return match
        }
        return groups.first
    }

    func activate() {
        self.controller.update(configuration: self.configuration)
        self.controller.refreshIfStale()
        self.agentSessions.refreshOnMenuOpen()
    }

    func refreshAll() {
        self.controller.update(configuration: self.configuration)
        let requests = SpendDashboardSource.codexRequests(settings: self.settings, store: self.store)
        self.store.refreshSpendDashboard(accounts: requests)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await ProviderInteractionContext.$current.withValue(.userInitiated) {
                await self.store.refresh(enrichmentMode: .forcedBackground, includeOverviewAccounts: true)
            }
            await self.agentSessions.refreshLocal()
        }
    }

    func allFleetItems(now: Date = Date()) -> [FloatingMonitorAccountItem] {
        FloatingMonitorModel.buildItems(store: self.store, settings: self.settings, now: now)
    }

    func filteredFleetItems(from allItems: [FloatingMonitorAccountItem]) -> [FloatingMonitorAccountItem] {
        guard let filter = self.selectedProviderFilter else { return allItems }
        return allItems.filter { $0.provider.instanceID == filter }
    }

    func kpiData(
        fleetItems: [FloatingMonitorAccountItem],
        group: SpendDashboardModel.CurrencyGroup?,
        now: Date = Date()) -> UsageAnalyticsKPIData
    {
        let spendText: String
        let tokensText: String

        if let group {
            if let filter = self.selectedProviderFilter {
                let matchingRows = group.providers.filter { $0.provider == filter }
                let costs = matchingRows.compactMap(\.totalCost)
                let hasPartial = matchingRows.contains(where: {
                    $0.costIsLowerBound || $0.incompleteRequestCount > 0 || $0.totalCost == nil
                })
                if !costs.isEmpty {
                    let sum = costs.reduce(0, +)
                    let formatted = UsageFormatter.currencyString(sum, currencyCode: group.currencyCode)
                    spendText = hasPartial ? "~\(formatted)" : formatted
                } else {
                    spendText = "—"
                }
                let tokenRows = matchingRows.compactMap(\.totalTokens)
                if !tokenRows.isEmpty {
                    let total = tokenRows.reduce(0.0) { $0 + Double($1) }
                    tokensText = total.isFinite && total <= Double(Int.max)
                        ? UsageFormatter.tokenCountString(Int(total))
                        : "—"
                } else {
                    tokensText = "—"
                }
            } else {
                spendText = group.totalCost != nil ? spendDashboardGroupCostText(group) : "—"
                tokensText = group.totalTokens.map {
                    let base = UsageFormatter.tokenCountString($0)
                    return group.hasPartialTokens ? "~\(base)" : base
                } ?? "—"
            }
        } else {
            spendText = "—"
            tokensText = "—"
        }

        let readyCount = fleetItems.count(where: \.isReady)
        let exhaustedCount = fleetItems.count(where: \.isAnyLaneExhausted)
        let accountsReadyText = "\(readyCount) / \(fleetItems.count)"

        var soonest: (title: String, date: Date, exhausted: Bool)?
        for item in fleetItems {
            for lane in item.allLanes {
                guard let reset = lane.resetsAt, reset > now else { continue }
                if let current = soonest {
                    if reset < current.date {
                        soonest = ("\(item.shortChipTitle) · \(lane.title)", reset, lane.isExhausted)
                    }
                } else {
                    soonest = ("\(item.shortChipTitle) · \(lane.title)", reset, lane.isExhausted)
                }
            }
        }

        let countdown: String? = soonest.map { entry in
            let compact = UsageFormatter.resetCountdownDuration(from: entry.date, now: now)
            return entry.exhausted ? "× \(compact)" : compact
        }

        let filteredLiveCount = self.liveSessionCount(for: self.selectedProviderFilter)

        return UsageAnalyticsKPIData(
            totalSpendText: spendText,
            totalTokensText: tokensText,
            accountsReadyText: accountsReadyText,
            exhaustedCount: exhaustedCount,
            soonestResetTitle: soonest?.title,
            soonestResetCountdown: countdown,
            liveSessionsCount: filteredLiveCount)
    }

    private func liveSessionCount(for providerFilter: ProviderInstanceID?) -> Int {
        let allLive = self.agentSessions.localSessions
            + self.agentSessions.remoteHosts.filter { $0.error == nil }.flatMap(\.sessions)
        guard let providerFilter else { return allLive.count }
        return allLive.count { Self.providerInstanceID(for: $0.provider) == providerFilter }
    }

    func filteredProjects(in group: SpendDashboardModel.CurrencyGroup) -> [SpendDashboardModel.ProjectRow] {
        Self.filterProjects(
            group.projects,
            providerFilter: self.selectedProviderFilter,
            searchQuery: self.searchQuery,
            showIndependentChats: self.showIndependentChats)
    }

    func filteredModels(in group: SpendDashboardModel.CurrencyGroup) -> [SpendDashboardModel.ModelRow] {
        Self.filterModels(
            group.models,
            providerFilter: self.selectedProviderFilter,
            searchQuery: self.searchQuery)
    }

    func tokenMixSlices(in group: SpendDashboardModel.CurrencyGroup) -> [UsageAnalyticsTokenMixSlice] {
        if let filter = self.selectedProviderFilter {
            let filteredMix = group.models
                .filter { $0.provider == filter }
                .reduce(into: CostUsageTokenMix()) { acc, row in
                    acc.merge(row.tokenMix)
                }
            return Self.buildTokenMixSlices(from: filteredMix)
        }
        return Self.buildTokenMixSlices(from: group.tokenMix)
    }

    func filteredDailyPoints(in group: SpendDashboardModel.CurrencyGroup) -> [SpendDashboardModel.DailyPoint] {
        Self.restackedDailyPoints(group.dailyPoints, providerFilter: self.selectedProviderFilter)
    }

    func filteredHourlyPoints(in group: SpendDashboardModel.CurrencyGroup) -> [SpendDashboardModel.HourlyPoint] {
        Self.restackedHourlyPoints(group.hourlyPoints, providerFilter: self.selectedProviderFilter)
    }

    func mergedSessions(
        in group: SpendDashboardModel.CurrencyGroup?,
        now: Date = Date()) -> [UsageAnalyticsSessionSummary]
    {
        Self.buildMergedSessions(
            historicalSessions: group?.sessions ?? [],
            liveLocalSessions: self.agentSessions.localSessions,
            liveRemoteHosts: self.agentSessions.remoteHosts,
            providerFilter: self.selectedProviderFilter,
            searchQuery: self.searchQuery,
            subagentsOnly: self.showSubagentsOnly,
            hidePersonalInfo: self.settings.hidePersonalInfo,
            now: now)
    }

    // MARK: - Pure Testable Helpers

    nonisolated static func providerInstanceID(for provider: AgentSession.Provider) -> ProviderInstanceID {
        switch provider {
        case .codex: .codex
        case .claude: .claude
        case .pi: .pi
        }
    }

    nonisolated static func restackedDailyPoints(
        _ points: [SpendDashboardModel.DailyPoint],
        providerFilter: ProviderInstanceID?) -> [SpendDashboardModel.DailyPoint]
    {
        guard let providerFilter else { return points }
        var runningTotals: [Date: Double] = [:]
        return points.compactMap { point in
            guard point.provider == providerFilter else { return nil }
            let start = runningTotals[point.day] ?? 0
            let end = start + point.cost
            runningTotals[point.day] = end
            return SpendDashboardModel.DailyPoint(
                sourceID: point.sourceID,
                provider: point.provider,
                providerName: point.providerName,
                day: point.day,
                cost: point.cost,
                stackStart: start,
                stackEnd: end)
        }
    }

    nonisolated static func restackedHourlyPoints(
        _ points: [SpendDashboardModel.HourlyPoint],
        providerFilter: ProviderInstanceID?) -> [SpendDashboardModel.HourlyPoint]
    {
        guard let providerFilter else { return points }
        var runningTotals: [Date: Double] = [:]
        return points.compactMap { point in
            guard point.provider == providerFilter else { return nil }
            let start = runningTotals[point.hour] ?? 0
            let end = start + point.cost
            runningTotals[point.hour] = end
            return SpendDashboardModel.HourlyPoint(
                sourceID: point.sourceID,
                provider: point.provider,
                providerName: point.providerName,
                hour: point.hour,
                cost: point.cost,
                stackStart: start,
                stackEnd: end)
        }
    }

    nonisolated static func filterProjects(
        _ rows: [SpendDashboardModel.ProjectRow],
        providerFilter: ProviderInstanceID?,
        searchQuery: String,
        showIndependentChats: Bool) -> [SpendDashboardModel.ProjectRow]
    {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows
            .filter { row in
                guard showIndependentChats || !row.isProjectless else { return false }
                if let providerFilter, row.provider != providerFilter { return false }
                if !query.isEmpty {
                    let hay = "\(row.projectName) \(row.providerName) \(row.path ?? "")".lowercased()
                    guard hay.contains(query) else { return false }
                }
                return true
            }
            .enumerated()
            .map { index, row in
                var copy = row
                copy.rank = index + 1
                return copy
            }
    }

    nonisolated static func filterModels(
        _ rows: [SpendDashboardModel.ModelRow],
        providerFilter: ProviderInstanceID?,
        searchQuery: String) -> [SpendDashboardModel.ModelRow]
    {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows.filter { row in
            if let providerFilter, row.provider != providerFilter { return false }
            if !query.isEmpty {
                let hay = "\(row.modelName) \(row.providerName)".lowercased()
                guard hay.contains(query) else { return false }
            }
            return true
        }
    }

    /// Primary I/O (`input` + `output`) are mutually exclusive across providers and get bar shares
    /// using safe `Double` math. Cache read/write and reasoning can overlap I/O totals on Codex/OpenAI,
    /// so they are returned as standalone facets (`primaryIOShare == nil`) without double-counting.
    nonisolated static func buildTokenMixSlices(from mix: CostUsageTokenMix) -> [UsageAnalyticsTokenMixSlice] {
        let input = max(0, mix.inputTokens ?? 0)
        let output = max(0, mix.outputTokens ?? 0)
        let ioTotal = Double(input) + Double(output)

        var slices: [UsageAnalyticsTokenMixSlice] = []
        if input > 0 {
            slices.append(UsageAnalyticsTokenMixSlice(
                kind: .input,
                label: L("Input"),
                tokens: input,
                primaryIOShare: ioTotal > 0 ? Double(input) / ioTotal : nil))
        }
        if output > 0 {
            slices.append(UsageAnalyticsTokenMixSlice(
                kind: .output,
                label: L("Output"),
                tokens: output,
                primaryIOShare: ioTotal > 0 ? Double(output) / ioTotal : nil))
        }
        if let cacheRead = mix.cacheReadTokens, cacheRead > 0 {
            slices.append(UsageAnalyticsTokenMixSlice(
                kind: .cacheRead,
                label: L("Cache read"),
                tokens: cacheRead,
                primaryIOShare: nil))
        }
        if let cacheCreation = mix.cacheCreationTokens, cacheCreation > 0 {
            slices.append(UsageAnalyticsTokenMixSlice(
                kind: .cacheCreation,
                label: L("Cache write"),
                tokens: cacheCreation,
                primaryIOShare: nil))
        }
        if let reasoning = mix.reasoningTokens, reasoning > 0 {
            slices.append(UsageAnalyticsTokenMixSlice(
                kind: .reasoning,
                label: L("Reasoning"),
                tokens: reasoning,
                primaryIOShare: nil))
        }
        return slices
    }

    nonisolated static func buildMergedSessions(
        historicalSessions: [SpendDashboardModel.SessionRow],
        liveLocalSessions: [AgentSession],
        liveRemoteHosts: [RemoteSessionHostResult],
        providerFilter: ProviderInstanceID?,
        searchQuery: String,
        subagentsOnly: Bool,
        hidePersonalInfo: Bool,
        now: Date = Date()) -> [UsageAnalyticsSessionSummary]
    {
        struct MergeKey: Hashable {
            let provider: ProviderInstanceID
            let sessionID: String
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var mergedByKey: [MergeKey: UsageAnalyticsSessionSummary] = [:]
        var orderedKeys: [MergeKey] = []

        func register(_ summary: UsageAnalyticsSessionSummary) {
            let key = MergeKey(provider: summary.provider, sessionID: summary.sessionID)
            if mergedByKey[key] == nil {
                orderedKeys.append(key)
            }
            mergedByKey[key] = summary
        }

        for row in historicalSessions {
            let isSub = Self.isLikelySubagent(
                title: row.title,
                sessionID: row.sessionID,
                sourceTag: row.sourceName)
            let rawTitle = row.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (rawTitle?.isEmpty == false ? rawTitle! : row.projectName) ?? row.sessionID
            let redactedTitle = hidePersonalInfo ? "Session \(row.sessionID.prefix(6))" : title
            register(UsageAnalyticsSessionSummary(
                id: "hist:\(row.id)",
                sessionID: row.sessionID,
                title: redactedTitle,
                provider: row.provider,
                providerName: row.sourceName ?? row.provider.rawValue.capitalized,
                projectName: hidePersonalInfo ? nil : row.projectName,
                modelName: row.modelName,
                lastActivity: row.lastActivity,
                totalTokens: row.totalTokens,
                totalCost: row.totalCost,
                isLive: false,
                isActiveLive: false,
                isSubagent: isSub,
                sourceTag: row.sourceName,
                toolActivitySource: row.toolActivitySource))
        }

        func mergeLive(_ session: AgentSession, remoteHost: String?) {
            let providerID = Self.providerInstanceID(for: session.provider)
            let key = MergeKey(provider: providerID, sessionID: session.id)
            let isSub = Self.isLikelySubagent(
                title: session.sessionName,
                sessionID: session.id,
                sourceTag: session.dialect?.rawValue ?? session.source.rawValue)
            let rawTitle = session.sessionName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let projectLabel = session.projectName
                ?? session.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }
            let title = (rawTitle?.isEmpty == false ? rawTitle! : projectLabel) ?? session.id
            let redactedTitle = hidePersonalInfo ? "Session \(session.id.prefix(6))" : title
            let liveActivity = session.lastActivityAt ?? session.startedAt ?? now

            if let existing = mergedByKey[key] {
                mergedByKey[key] = UsageAnalyticsSessionSummary(
                    id: existing.id,
                    sessionID: existing.sessionID,
                    title: existing.title,
                    provider: existing.provider,
                    providerName: existing.providerName,
                    projectName: existing.projectName ?? (hidePersonalInfo ? nil : projectLabel),
                    modelName: existing.modelName,
                    lastActivity: max(existing.lastActivity, liveActivity),
                    totalTokens: existing.totalTokens,
                    totalCost: existing.totalCost,
                    isLive: true,
                    isActiveLive: existing.isActiveLive || session.state == .active,
                    isSubagent: existing.isSubagent || isSub,
                    sourceTag: remoteHost ?? existing.sourceTag ?? session.source.rawValue,
                    toolActivitySource: existing.toolActivitySource)
            } else {
                register(UsageAnalyticsSessionSummary(
                    id: "live:\(remoteHost ?? "local"):\(session.id)",
                    sessionID: session.id,
                    title: redactedTitle,
                    provider: providerID,
                    providerName: providerID.rawValue.capitalized,
                    projectName: hidePersonalInfo ? nil : projectLabel,
                    modelName: nil,
                    lastActivity: liveActivity,
                    totalTokens: nil,
                    totalCost: nil,
                    isLive: true,
                    isActiveLive: session.state == .active,
                    isSubagent: isSub,
                    sourceTag: remoteHost ?? session.source.rawValue,
                    toolActivitySource: nil))
            }
        }

        for session in liveLocalSessions {
            mergeLive(session, remoteHost: nil)
        }
        for host in liveRemoteHosts where host.error == nil {
            for session in host.sessions {
                mergeLive(session, remoteHost: host.host)
            }
        }

        return orderedKeys
            .compactMap { mergedByKey[$0] }
            .filter { item in
                if let providerFilter, item.provider != providerFilter { return false }
                if subagentsOnly, !item.isSubagent { return false }
                if !query.isEmpty {
                    let parts = [item.title, item.projectName, item.modelName, item.providerName, item.sourceTag]
                    let hay = parts.compactMap(\.self).joined(separator: " ").lowercased()
                    guard hay.contains(query) else { return false }
                }
                return true
            }
            .sorted { lhs, rhs in
                if lhs.isActiveLive != rhs.isActiveLive { return lhs.isActiveLive }
                if lhs.isLive != rhs.isLive { return lhs.isLive }
                return lhs.lastActivity > rhs.lastActivity
            }
    }

    nonisolated static func isLikelySubagent(title: String?, sessionID: String, sourceTag: String?) -> Bool {
        let combined = [title, sessionID, sourceTag]
            .compactMap(\.self)
            .joined(separator: " ")
            .lowercased()
        let markers = ["subagent", "sub-agent", "thread_spawn", "delegated-task"]
        return markers.contains(where: combined.contains)
    }

    nonisolated static func scrubReadout(
        forDay day: Date,
        in group: SpendDashboardModel.CurrencyGroup,
        providerFilter: ProviderInstanceID? = nil) -> UsageAnalyticsScrubReadout?
    {
        let cal = group.calendar
        guard let summary = group.dailySummaries.first(where: { cal.isDate($0.day, inSameDayAs: day) }) else {
            return nil
        }
        let matchingProviders = summary.providers.filter { row in
            providerFilter.map { row.provider == $0 } ?? true
        }
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        format.timeZone = group.timeZone
        let title = summary.day.formatted(format)

        let costText: String
        let tokensText: String?
        if providerFilter != nil {
            let costs = matchingProviders.compactMap(\.totalCost)
            let isPartial = matchingProviders.contains { $0.costIsLowerBound || $0.incompleteRequestCount > 0 }
            if !costs.isEmpty {
                let raw = UsageFormatter.currencyString(costs.reduce(0, +), currencyCode: group.currencyCode)
                costText = isPartial ? "~\(raw)" : raw
            } else {
                costText = "—"
            }
            let tokens = matchingProviders.compactMap(\.totalTokens)
            let sumTokens = tokens.reduce(0.0) { $0 + Double($1) }
            tokensText = (!tokens.isEmpty && sumTokens <= Double(Int.max))
                ? L("%@ tokens", UsageFormatter.tokenCountString(Int(sumTokens)))
                : nil
        } else {
            costText = spendDashboardLedgerCostText(summary, currencyCode: group.currencyCode)
            tokensText = summary.totalTokens.map { L("%@ tokens", UsageFormatter.tokenCountString($0)) }
        }

        let breakdown = matchingProviders
            .filter { ($0.totalCost ?? 0) > 0 || ($0.totalTokens ?? 0) > 0 }
            .sorted { ($0.totalCost ?? 0) > ($1.totalCost ?? 0) }
            .prefix(4)
            .map { row in
                let value = row.totalCost.map {
                    UsageFormatter.currencyString($0, currencyCode: group.currencyCode)
                } ?? row.totalTokens.map(UsageFormatter.tokenCountString) ?? "—"
                return UsageAnalyticsScrubReadout.BreakdownRow(name: row.displayName, costText: value)
            }
        return UsageAnalyticsScrubReadout(
            title: title,
            costText: costText,
            tokensText: tokensText,
            providerBreakdown: breakdown)
    }

    nonisolated static func scrubReadout(
        forHour hour: Date,
        in group: SpendDashboardModel.CurrencyGroup,
        providerFilter: ProviderInstanceID? = nil) -> UsageAnalyticsScrubReadout?
    {
        let cal = group.calendar
        let matching = group.hourlyPoints.filter { point in
            guard cal.isDate(point.hour, equalTo: hour, toGranularity: .hour) else { return false }
            return providerFilter.map { point.provider == $0 } ?? true
        }
        guard !matching.isEmpty else { return nil }
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = group.timeZone
        let title = matching[0].hour.formatted(format)
        let totalCost = matching.reduce(0) { $0 + $1.cost }
        let costText = UsageFormatter.currencyString(totalCost, currencyCode: group.currencyCode)
        let breakdown = matching
            .sorted { $0.cost > $1.cost }
            .prefix(4)
            .map { point in
                UsageAnalyticsScrubReadout.BreakdownRow(
                    name: point.providerName,
                    costText: UsageFormatter.currencyString(point.cost, currencyCode: group.currencyCode))
            }
        return UsageAnalyticsScrubReadout(
            title: title,
            costText: costText,
            tokensText: nil,
            providerBreakdown: breakdown)
    }
}
