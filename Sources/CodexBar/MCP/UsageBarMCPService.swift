import CodexBarCore
import Foundation

// MARK: - UsageBarMCPLaneItem

struct UsageBarMCPLaneItem: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let percentLeft: Double?
    let unavailable: Bool
    let resetsAt: String?
    let resetsInSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case percentLeft
        case unavailable
        case resetsAt
        case resetsInSeconds
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.id, forKey: .id)
        try container.encode(self.title, forKey: .title)
        if let percentLeft = self.percentLeft {
            try container.encode(percentLeft, forKey: .percentLeft)
        } else {
            try container.encodeNil(forKey: .percentLeft)
        }
        try container.encode(self.unavailable, forKey: .unavailable)
        try container.encodeIfPresent(self.resetsAt, forKey: .resetsAt)
        try container.encodeIfPresent(self.resetsInSeconds, forKey: .resetsInSeconds)
    }
}

// MARK: - UsageBarMCPAccountItem

struct UsageBarMCPAccountItem: Codable, Equatable, Sendable {
    let id: String
    let provider: String
    let label: String
    let measuredAt: String?
    let ageSeconds: Int?
    let stale: Bool
    let refreshFailed: Bool
    let lanes: [UsageBarMCPLaneItem]
}

// MARK: - UsageBarMCPProviderItem

struct UsageBarMCPProviderItem: Codable, Equatable, Sendable {
    let provider: String
    let measuredAt: String
    let ageSeconds: Int
    let stale: Bool
    let lanes: [UsageBarMCPLaneItem]
}

// MARK: - UsageBarMCPUsageResponse

struct UsageBarMCPUsageResponse: Codable, Equatable, Sendable {
    let generatedAt: String?
    let snapshotAgeSeconds: Int?
    let enabledProviders: [String]
    let accounts: [UsageBarMCPAccountItem]
    let providerEntries: [UsageBarMCPProviderItem]
}

// MARK: - UsageBarMCPRefreshResponse

struct UsageBarMCPRefreshResponse: Codable, Equatable, Sendable {
    let provider: String
    let refreshed: Bool
    let throttled: Bool
    let retryAfterSeconds: Int?
    let usage: UsageBarMCPUsageResponse
}

// MARK: - UsageBarMCPService

@MainActor
final class UsageBarMCPService: UsageBarMCPBackend {
    static let defaultCooldownSeconds: TimeInterval = 15
    nonisolated static let staleThresholdSeconds: TimeInterval = 24 * 60 * 60

    private let store: UsageStore
    private let cooldownSeconds: TimeInterval
    private let now: @MainActor () -> Date
    private let fallbackSnapshotLoader: @MainActor () -> WidgetSnapshot?
    private var lastRefreshAtByTarget: [String: Date] = [:]

    init(
        store: UsageStore,
        cooldownSeconds: TimeInterval = UsageBarMCPService.defaultCooldownSeconds,
        now: @escaping @MainActor () -> Date = { Date() },
        fallbackSnapshotLoader: @escaping @MainActor () -> WidgetSnapshot? = { WidgetSnapshotStore.load() })
    {
        self.store = store
        self.cooldownSeconds = cooldownSeconds
        self.now = now
        self.fallbackSnapshotLoader = fallbackSnapshotLoader
    }

    func readUsage(provider: String?, account: String?) async -> UsageBarMCPToolResult {
        if let providerError = self.validateProviderFilter(provider) {
            return .failure(providerError)
        }
        let response = self.currentUsageResponse(providerFilter: provider, accountFilter: account)
        return .success(response)
    }

    func refreshUsage(provider: String?) async -> UsageBarMCPToolResult {
        let normalized = self.normalizedFilter(provider)
        let targetKey: String
        let targetProvider: UsageProvider?
        if let normalized, normalized != "all" {
            guard let parsed = UsageProvider(rawValue: normalized) else {
                let enabledText = self.enabledProviderNames().joined(separator: ", ")
                return .failure(
                    "Unknown provider '\(normalized)'. Enabled providers: "
                        + "\(enabledText.isEmpty ? "none" : enabledText).")
            }
            guard self.store.enabledProviders().contains(parsed.instanceID) else {
                return .failure("Provider '\(parsed.rawValue)' is currently disabled or unavailable in UsageBar.")
            }
            targetKey = parsed.rawValue
            targetProvider = parsed
        } else {
            targetKey = "all"
            targetProvider = nil
        }

        let startNow = self.now()
        if let lastRefresh = self.lastRefreshAtByTarget[targetKey] {
            let elapsed = startNow.timeIntervalSince(lastRefresh)
            if elapsed >= 0, elapsed < self.cooldownSeconds {
                let retryAfter = max(1, Int(ceil(self.cooldownSeconds - elapsed)))
                let currentUsage = self.currentUsageResponse(
                    providerFilter: targetProvider?.rawValue,
                    accountFilter: nil)
                return .success(UsageBarMCPRefreshResponse(
                    provider: targetKey,
                    refreshed: false,
                    throttled: true,
                    retryAfterSeconds: retryAfter,
                    usage: currentUsage))
            }
        }

        await ProviderInteractionContext.$current.withValue(.background) {
            if let targetProvider {
                await self.store.refreshProvider(targetProvider, coalesceIfRefreshing: true)
                self.store.persistWidgetSnapshot(reason: "mcp-refresh")
            } else {
                await self.store.refresh()
            }
        }

        self.lastRefreshAtByTarget[targetKey] = self.now()
        let updatedUsage = self.currentUsageResponse(
            providerFilter: targetProvider?.rawValue,
            accountFilter: nil)
        return .success(UsageBarMCPRefreshResponse(
            provider: targetKey,
            refreshed: true,
            throttled: false,
            retryAfterSeconds: nil,
            usage: updatedUsage))
    }

    private func currentUsageResponse(providerFilter: String?, accountFilter: String?) -> UsageBarMCPUsageResponse {
        let snapshot = self.store.lastQueuedWidgetSnapshot ?? self.fallbackSnapshotLoader()
        let enabled = self.enabledProviderNames()
        return Self.buildUsageResponse(
            from: snapshot,
            enabledProviders: enabled,
            hidePersonalInfo: self.store.settings.hidePersonalInfo,
            providerFilter: providerFilter,
            accountFilter: accountFilter,
            now: self.now())
    }

    private func enabledProviderNames() -> [String] {
        self.store.enabledProviders().map(\.rawValue)
    }

    private func normalizedFilter(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed.lowercased()
    }

    private func validateProviderFilter(_ provider: String?) -> String? {
        guard let normalized = self.normalizedFilter(provider), normalized != "all" else { return nil }
        guard UsageProvider(rawValue: normalized) != nil else {
            let enabledText = self.enabledProviderNames().joined(separator: ", ")
            return "Unknown provider '\(normalized)'. Enabled providers: "
                + "\(enabledText.isEmpty ? "none" : enabledText)."
        }
        return nil
    }

    nonisolated static func buildUsageResponse(
        from snapshot: WidgetSnapshot?,
        enabledProviders: [String],
        hidePersonalInfo: Bool,
        providerFilter: String? = nil,
        accountFilter: String? = nil,
        now: Date = Date()) -> UsageBarMCPUsageResponse
    {
        let normalizedProvider = providerFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let effectiveProviderFilter = (normalizedProvider?.isEmpty == false && normalizedProvider != "all")
            ? normalizedProvider
            : nil
        let normalizedAccount = accountFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let effectiveAccountFilter = normalizedAccount?.isEmpty == false ? normalizedAccount : nil

        guard let snapshot else {
            return UsageBarMCPUsageResponse(
                generatedAt: nil,
                snapshotAgeSeconds: nil,
                enabledProviders: enabledProviders,
                accounts: [],
                providerEntries: [])
        }

        let formatter = Self.makeISO8601Formatter()
        var perProviderOrdinals: [String: Int] = [:]
        let mappedAccounts: [UsageBarMCPAccountItem] = snapshot.accounts.compactMap { account in
            let providerName = account.provider.rawValue
            let ordinal = (perProviderOrdinals[providerName] ?? 0) + 1
            perProviderOrdinals[providerName] = ordinal

            if let effectiveProviderFilter, providerName.lowercased() != effectiveProviderFilter {
                return nil
            }
            let safeLabel = self.safeAccountLabel(
                account.label,
                ordinal: ordinal,
                hidePersonalInfo: hidePersonalInfo)
            if let effectiveAccountFilter {
                let matchesID = account.id.lowercased() == effectiveAccountFilter
                let matchesLabel = safeLabel.lowercased().contains(effectiveAccountFilter)
                guard matchesID || matchesLabel else { return nil }
            }

            let measuredAt = account.usage?.updatedAt
            let ageSeconds = measuredAt.map { max(0, Int(now.timeIntervalSince($0))) }
            let refreshFailed = account.refreshFailed == true
            let staleByAge = measuredAt.map { now.timeIntervalSince($0) > Self.staleThresholdSeconds } ?? true
            let lanes = account.usage.map { Self.lanes(for: $0, now: now, formatter: formatter) } ?? []
            return UsageBarMCPAccountItem(
                id: account.id,
                provider: providerName,
                label: safeLabel,
                measuredAt: measuredAt.map { formatter.string(from: $0) },
                ageSeconds: ageSeconds,
                stale: refreshFailed || staleByAge,
                refreshFailed: refreshFailed,
                lanes: lanes)
        }

        let providersWithAccounts = Set(snapshot.accounts.map(\.provider.rawValue))
        let providerEntries: [UsageBarMCPProviderItem] = if effectiveAccountFilter == nil {
            snapshot.entries.compactMap { entry in
                let providerName = entry.provider.rawValue
                guard !providersWithAccounts.contains(providerName) else { return nil }
                if let effectiveProviderFilter, providerName.lowercased() != effectiveProviderFilter {
                    return nil
                }
                let ageSeconds = max(0, Int(now.timeIntervalSince(entry.updatedAt)))
                let stale = now.timeIntervalSince(entry.updatedAt) > Self.staleThresholdSeconds
                return UsageBarMCPProviderItem(
                    provider: providerName,
                    measuredAt: formatter.string(from: entry.updatedAt),
                    ageSeconds: ageSeconds,
                    stale: stale,
                    lanes: Self.lanes(for: entry, now: now, formatter: formatter))
            }
        } else {
            []
        }

        let resolvedEnabled = enabledProviders.isEmpty
            ? snapshot.enabledProviders.map(\.rawValue)
            : enabledProviders
        return UsageBarMCPUsageResponse(
            generatedAt: formatter.string(from: snapshot.generatedAt),
            snapshotAgeSeconds: max(0, Int(now.timeIntervalSince(snapshot.generatedAt))),
            enabledProviders: resolvedEnabled,
            accounts: mappedAccounts,
            providerEntries: providerEntries)
    }

    private nonisolated static func safeAccountLabel(
        _ rawLabel: String,
        ordinal: Int,
        hidePersonalInfo: Bool) -> String
    {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hidePersonalInfo else {
            return trimmed.isEmpty ? "Account \(ordinal)" : trimmed
        }
        guard !trimmed.isEmpty, !trimmed.contains("@") else {
            return "Account \(ordinal)"
        }
        return trimmed
    }

    private struct LaneFormatContext {
        let now: Date
        let formatter: ISO8601DateFormatter
    }

    private nonisolated static func lanes(
        for entry: WidgetSnapshot.ProviderEntry,
        now: Date,
        formatter: ISO8601DateFormatter) -> [UsageBarMCPLaneItem]
    {
        let context = LaneFormatContext(now: now, formatter: formatter)
        if let usageRows = entry.usageRows, !usageRows.isEmpty {
            return usageRows.map { row in
                self.makeLaneItem(
                    id: row.id,
                    title: row.title,
                    percentLeft: row.percentLeft,
                    resetsAt: row.window?.resetsAt,
                    context: context)
            }
        }
        let fallbackPairs: [(id: String, title: String, window: RateWindow?)] = [
            ("primary", "Session", entry.primary),
            ("secondary", "Weekly", entry.secondary),
            ("tertiary", "Tertiary", entry.tertiary),
        ]
        return fallbackPairs.compactMap { pair in
            guard let window = pair.window else { return nil }
            return self.makeLaneItem(
                id: pair.id,
                title: pair.title,
                percentLeft: window.remainingPercent,
                resetsAt: window.resetsAt,
                context: context)
        }
    }

    private nonisolated static func makeLaneItem(
        id: String,
        title: String,
        percentLeft: Double?,
        resetsAt: Date?,
        context: LaneFormatContext) -> UsageBarMCPLaneItem
    {
        let validPercent = percentLeft.flatMap { $0.isFinite ? $0 : nil }
        let resetsInSeconds = resetsAt.flatMap { date -> Int? in
            let delta = date.timeIntervalSince(context.now)
            return delta > 0 ? Int(delta) : nil
        }
        return UsageBarMCPLaneItem(
            id: id,
            title: title,
            percentLeft: validPercent,
            unavailable: validPercent == nil,
            resetsAt: resetsAt.map { context.formatter.string(from: $0) },
            resetsInSeconds: resetsInSeconds)
    }

    private nonisolated static func makeISO8601Formatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }
}
