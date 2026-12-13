import CodexBarCore
import Foundation

struct SavedAccountRefreshBackoff {
    let retryAt: Date
    private let failures: Int

    init(previous: Self?, rateLimited: Bool, now: Date) {
        self.failures = min(4, (previous?.failures ?? 0) + 1)
        let delay = (rateLimited ? 600.0 : 120.0) * pow(2, Double(self.failures - 1))
        self.retryAt = now.addingTimeInterval(min(900, delay))
    }
}

extension UsageStore {
    static let tokenAccountMenuSnapshotLimit = 6

    func savedAccountRefreshIsDue(provider: UsageProvider, key: String, now: Date) -> Bool {
        ProviderInteractionContext.current == .userInitiated ||
            (self.savedAccountRefreshBackoffs[provider]?[key]?.retryAt ?? .distantPast) <= now
    }

    func recordSavedAccountRefresh(provider: UsageProvider, key: String, outcome: ProviderFetchOutcome) {
        switch outcome.result {
        case .success:
            self.savedAccountRefreshBackoffs[provider]?[key] = nil
        case let .failure(error):
            guard !Self.errorIsCancellation(error) else { return }
            self.savedAccountRefreshBackoffs[provider, default: [:]][key] = SavedAccountRefreshBackoff(
                previous: self.savedAccountRefreshBackoffs[provider]?[key],
                rateLimited: Self.savedQuotaServiceStatus(error) == 429,
                now: Date())
        }
    }

    func limitedTokenAccounts(
        _ accounts: [ProviderTokenAccount],
        selected: ProviderTokenAccount?) -> [ProviderTokenAccount]
    {
        let limit = Self.tokenAccountMenuSnapshotLimit
        if accounts.count <= limit {
            return accounts
        }
        var limited = Array(accounts.prefix(limit))
        if let selected, !limited.contains(where: { $0.id == selected.id }) {
            limited.removeLast()
            limited.append(selected)
        }
        return limited
    }

    func limitedCodexVisibleAccounts(
        _ accounts: [CodexVisibleAccount],
        snapshots: [CodexAccountUsageSnapshot] = [],
        activeVisibleAccountID: String?) -> [CodexVisibleAccount]
    {
        let accounts = CodexAccountPresentationOrdering.orderedAccounts(
            accounts,
            snapshots: snapshots,
            activeVisibleAccountID: activeVisibleAccountID)
        let limit = Self.tokenAccountMenuSnapshotLimit
        if accounts.count <= limit {
            return accounts
        }
        var limited = Array(accounts.prefix(limit))
        if let activeVisibleAccountID,
           let active = accounts.first(where: { $0.id == activeVisibleAccountID }),
           !limited.contains(where: { $0.id == activeVisibleAccountID })
        {
            limited.removeLast()
            limited.append(active)
        }
        return limited
    }

    /// Preserves the projection's deterministic email order instead of reshuffling accounts by remaining quota.
    func stableLimitedCodexVisibleAccounts(
        _ accounts: [CodexVisibleAccount],
        activeVisibleAccountID: String?) -> [CodexVisibleAccount]
    {
        let limit = Self.tokenAccountMenuSnapshotLimit
        if accounts.count <= limit {
            return accounts
        }
        var limited = Array(accounts.prefix(limit))
        if let activeVisibleAccountID,
           let active = accounts.first(where: { $0.id == activeVisibleAccountID }),
           !limited.contains(where: { $0.id == activeVisibleAccountID })
        {
            limited.removeLast()
            limited.append(active)
        }
        return limited
    }

    static func codexAccountBackoffKey(_ account: CodexVisibleAccount) -> String {
        account.id + "\0" + (account.authFingerprint ?? "")
    }

    func dueCodexAccounts(
        in projection: CodexVisibleAccountProjection,
        requestedAccountIDs: Set<String>?) -> [CodexVisibleAccount]
    {
        let candidates = self.limitedCodexVisibleAccounts(
            projection.visibleAccounts.filter { requestedAccountIDs?.contains($0.id) ?? true },
            snapshots: self.codexAccountSnapshots,
            activeVisibleAccountID: projection.activeVisibleAccountID)
        if requestedAccountIDs != nil { return candidates }
        guard candidates.count > 1 else {
            self.codexAccountSnapshots = []
            return []
        }
        let keys = Set(projection.visibleAccounts.map(Self.codexAccountBackoffKey))
        self.savedAccountRefreshBackoffs[.codex] = self.savedAccountRefreshBackoffs[.codex]?.filter {
            keys.contains($0.key)
        }
        let now = Date()
        return candidates.filter {
            self.savedAccountRefreshIsDue(provider: .codex, key: Self.codexAccountBackoffKey($0), now: now)
        }
    }

    func dueTokenAccounts(
        _ candidates: [ProviderTokenAccount],
        allAccounts: [ProviderTokenAccount],
        provider: UsageProvider) -> [ProviderTokenAccount]
    {
        guard provider == .antigravity else { return candidates }
        let keys = Set(allAccounts.map { self.tokenAccountSnapshotCacheKey(provider: provider, account: $0) })
        self.savedAccountRefreshBackoffs[provider] = self.savedAccountRefreshBackoffs[provider]?.filter {
            keys.contains($0.key)
        }
        let now = Date()
        return candidates.filter {
            self.savedAccountRefreshIsDue(
                provider: provider,
                key: self.tokenAccountSnapshotCacheKey(provider: provider, account: $0),
                now: now)
        }
    }

    func refreshProviderIncludingOverviewAccounts(
        _ provider: UsageProvider,
        coalesceIfRefreshing: Bool,
        includeOverviewAccounts: Bool) async
    {
        // Provider-specific by design: Codex Overview expands beyond the account-tab layout and batch cap.
        if includeOverviewAccounts, provider == .codex, self.settings.mergedOverviewAllAccounts,
           !self.shouldUseAmbientCodexPATForUsage()
        {
            let accounts = self.freshCodexVisibleAccountProjectionForAccountRefresh().visibleAccounts
            if accounts.count > 1 {
                let requestedIDs = Set(accounts.map(\.id))
                // Keep the whole batch scope after the UI has cleared its completed account IDs.
                let coalescedBatch = coalesceIfRefreshing ? self.codexAccountRefreshBatch : nil
                var canReuseBatch = true
                while !self.codexSettingsRefreshingAccountIDs.isEmpty ||
                    (coalesceIfRefreshing && self.providerRefreshCoordinator
                        .coalescingState(for: provider.instanceID) != nil)
                {
                    guard !Task.isCancelled else { return }
                    if let running = self.providerRefreshCoordinator.coalescingState(for: provider.instanceID) {
                        if await self.providerRefreshCoordinator.wait(for: provider.instanceID, state: running)
                            == .retryRequired
                        {
                            canReuseBatch = false
                        }
                    } else {
                        // The batch owner still needs to clear its IDs or start the next batch.
                        try? await Task.sleep(for: .milliseconds(20))
                    }
                }
                guard !Task.isCancelled else { return }
                if canReuseBatch, let coalescedBatch, coalescedBatch.completed,
                   requestedIDs.isSubset(of: coalescedBatch.accountIDs)
                {
                    return
                }
                await self.refreshCodexAccounts(requestedIDs)
                return
            }
        }
        await self.refreshProvider(provider, coalesceIfRefreshing: coalesceIfRefreshing)
    }

    func freshCodexVisibleAccountsForSnapshotHydration() -> [CodexVisibleAccount] {
        self.freshCodexVisibleAccountProjectionForAccountRefresh().visibleAccounts
    }

    func tokenAccounts(for provider: UsageProvider) -> [ProviderTokenAccount] {
        guard TokenAccountSupportCatalog.support(for: provider) != nil else { return [] }
        return self.settings.tokenAccounts(for: provider)
    }

    func shouldFetchAllTokenAccounts(provider: UsageProvider, accounts: [ProviderTokenAccount]) -> Bool {
        guard TokenAccountSupportCatalog.support(for: provider) != nil else { return false }
        guard self.settings.effectiveSelectedTokenAccount(for: provider) != nil else { return false }
        return self.settings.accountWidgetsEnabled && !accounts.isEmpty
            || self.settings.multiAccountMenuLayout == .stacked && accounts.count > 1
    }

    func shouldFetchAllCodexVisibleAccounts() -> Bool {
        // PAT is not a per-visible-account credential. Fan-out would fetch the same token for
        // every row and then reject its whoami identity against other accounts.
        guard !self.shouldUseAmbientCodexPATForUsage() else { return false }
        let projection = self.freshCodexVisibleAccountProjectionForAccountRefresh()
        return (self.settings.multiAccountMenuLayout == .stacked || self.settings.accountWidgetsEnabled)
            && projection.visibleAccounts.count > 1
    }
}
