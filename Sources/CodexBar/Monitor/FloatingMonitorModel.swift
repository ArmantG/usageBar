import AppKit
import CodexBarCore
import Foundation
import Observation
import SwiftUI

enum FloatingMonitorTarget: Hashable, Sendable {
    case all
    case account(String)
}

enum FloatingMonitorDensity: String, CaseIterable, Sendable {
    case compact
    case expanded
}

struct FloatingMonitorLane: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let usedPercent: Double
    let remainingPercent: Double
    let resetsAt: Date?
    let resetDescription: String?
    let paceDeltaPercent: Double?
    let paceSummary: String?
    let runOutSummary: String?
    let isExhausted: Bool
    let isPrimarySession: Bool

    func displayPercent(showUsed: Bool) -> Double {
        (showUsed ? self.usedPercent : self.remainingPercent).clamped(to: 0...100)
    }

    func countdownText(now: Date) -> String? {
        guard let resetsAt = self.resetsAt else {
            return self.resetDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard resetsAt > now else { return L("Resetting…") }
        let compact = UsageFormatter.resetCountdownDuration(from: resetsAt, now: now)
        return self.isExhausted ? "× \(compact)" : compact
    }
}

struct FloatingMonitorAccountItem: Identifiable, Equatable, Sendable {
    let id: String
    let provider: UsageProvider
    let providerName: String
    let accountLabel: String?
    let planText: String?
    let accentHex: String
    let sessionLane: FloatingMonitorLane?
    let weeklyLane: FloatingMonitorLane?
    let extraLanes: [FloatingMonitorLane]
    let burndownModel: QuotaBurndownModel?
    let lastUpdatedAt: Date?
    let errorMessage: String?
    let isStale: Bool

    var displayTitle: String {
        if let accountLabel, !accountLabel.isEmpty {
            return "\(self.providerName) · \(accountLabel)"
        }
        return self.providerName
    }

    var shortChipTitle: String {
        if let accountLabel, !accountLabel.isEmpty {
            return Self.compactAccountLabel(accountLabel)
        }
        return self.providerName
    }

    var headlineLane: FloatingMonitorLane? {
        self.sessionLane ?? self.weeklyLane ?? self.extraLanes.first
    }

    var allLanes: [FloatingMonitorLane] {
        [self.sessionLane, self.weeklyLane].compactMap(\.self) + self.extraLanes
    }

    var isAnyLaneExhausted: Bool {
        self.allLanes.contains(where: \.isExhausted)
    }

    var isReady: Bool {
        !self.allLanes.isEmpty && !self.isAnyLaneExhausted && self.errorMessage == nil && !self.isStale
    }

    var lowestRemainingPercent: Double? {
        self.allLanes.map(\.remainingPercent).min()
    }

    var soonestResetAt: Date? {
        self.allLanes.compactMap(\.resetsAt).min()
    }

    static func compactAccountLabel(_ label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if let atIndex = trimmed.firstIndex(of: "@") {
            let local = String(trimmed[..<atIndex])
            return local.count > 12 ? String(local.prefix(11)) + "…" : local
        }
        return trimmed.count > 14 ? String(trimmed.prefix(13)) + "…" : trimmed
    }
}

@MainActor
@Observable
final class FloatingMonitorModel {
    private static let pinnedDefaultsKey = "floatingMonitorPinnedOnTop"
    private static let densityDefaultsKey = "floatingMonitorDensity"
    private static let selectedTargetDefaultsKey = "floatingMonitorSelectedTarget"

    let store: UsageStore
    let settings: SettingsStore
    private let userDefaults: UserDefaults

    var selectedTarget: FloatingMonitorTarget {
        didSet {
            switch self.selectedTarget {
            case .all:
                self.userDefaults.set("all", forKey: Self.selectedTargetDefaultsKey)
            case let .account(id):
                self.userDefaults.set(id, forKey: Self.selectedTargetDefaultsKey)
            }
        }
    }

    var density: FloatingMonitorDensity {
        didSet {
            self.userDefaults.set(self.density.rawValue, forKey: Self.densityDefaultsKey)
        }
    }

    var isPinnedOnTop: Bool {
        didSet {
            self.userDefaults.set(self.isPinnedOnTop, forKey: Self.pinnedDefaultsKey)
            self.onPinnedStateChanged?(self.isPinnedOnTop)
        }
    }

    var isRefreshing = false
    @ObservationIgnored var onPinnedStateChanged: (@MainActor (Bool) -> Void)?
    @ObservationIgnored var onOpenAnalytics: (@MainActor () -> Void)?

    init(
        store: UsageStore,
        settings: SettingsStore,
        userDefaults: UserDefaults = .standard)
    {
        self.store = store
        self.settings = settings
        self.userDefaults = userDefaults

        if userDefaults.object(forKey: Self.pinnedDefaultsKey) != nil {
            self.isPinnedOnTop = userDefaults.bool(forKey: Self.pinnedDefaultsKey)
        } else {
            self.isPinnedOnTop = true
        }
        if let rawDensity = userDefaults.string(forKey: Self.densityDefaultsKey),
           let parsed = FloatingMonitorDensity(rawValue: rawDensity)
        {
            self.density = parsed
        } else {
            self.density = .expanded
        }
        if let rawTarget = userDefaults.string(forKey: Self.selectedTargetDefaultsKey),
           !rawTarget.isEmpty,
           rawTarget != "all"
        {
            self.selectedTarget = .account(rawTarget)
        } else {
            self.selectedTarget = .all
        }
    }

    func items(now: Date = Date()) -> [FloatingMonitorAccountItem] {
        Self.buildItems(store: self.store, settings: self.settings, now: now)
    }

    func resolvedSelection(in items: [FloatingMonitorAccountItem]) -> FloatingMonitorTarget {
        switch self.selectedTarget {
        case .all:
            return .all
        case let .account(id):
            if items.contains(where: { $0.id == id }) {
                return .account(id)
            }
            return items.first.map { .account($0.id) } ?? .all
        }
    }

    func refreshAll() {
        guard !self.isRefreshing else { return }
        self.isRefreshing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isRefreshing = false }
            await ProviderInteractionContext.$current.withValue(.userInitiated) {
                await self.store.refresh(enrichmentMode: .forcedBackground, includeOverviewAccounts: true)
            }
        }
    }

    static func buildItems(
        store: UsageStore,
        settings: SettingsStore,
        now: Date = Date()) -> [FloatingMonitorAccountItem]
    {
        let providers = store.enabledFirstPartyProvidersForDisplay()
        var results: [FloatingMonitorAccountItem] = []

        for provider in providers {
            let meta = store.metadata(for: provider)
            let accentHex = ProviderAccentPalette.color(for: provider).hexString

            // ClaudeSwap takes precedence over ambient/token Claude usage when active.
            if let swapDisplay = store.claudeSwapMenuDisplay(for: provider, inspectedAccountID: nil),
               !swapDisplay.accounts.isEmpty
            {
                for (index, account) in swapDisplay.accounts.enumerated() {
                    let label = PersonalInfoRedactor.redactAccountLabel(
                        account.displayLabel,
                        isEnabled: settings.hidePersonalInfo,
                        ordinal: PersonalInfoRedactor.AccountOrdinal(index + 1))
                    let history = store.claudeSwapPlanUtilizationHistorySelection(for: account).histories
                    let isActive = account.id == swapDisplay.displayedAccount?.id
                    results.append(Self.makeItem(
                        id: "claude-swap:\(account.id.source):\(account.id.opaqueID)",
                        provider: provider,
                        providerName: meta.displayName,
                        accountLabel: label,
                        accentHex: accentHex,
                        snapshot: account.snapshot,
                        errorMessage: account.error,
                        isStale: account.snapshot == nil || account.error != nil,
                        isLiveActiveAccount: isActive,
                        histories: history,
                        store: store,
                        settings: settings,
                        now: now))
                }
                continue
            }

            // Multi-account Codex visible accounts.
            if provider == .codex,
               let projection = settings.codexVisibleAccountProjectionForMenuDisplay,
               projection.visibleAccounts.count > 1
            {
                let labels = CodexAccountSwitcherLabeling.labels(
                    for: projection.visibleAccounts,
                    hidePersonalInfo: settings.hidePersonalInfo)
                let activeID = projection.activeVisibleAccountID
                for account in projection.visibleAccounts {
                    let record = store.codexAccountSnapshots.first {
                        $0.id == account.id && UsageStore.codexPriorSnapshotAccountMatches($0.account, account: account)
                    }
                    let label: String = if settings.hidePersonalInfo {
                        labels[account.id] ?? L("Account")
                    } else {
                        account.customName ?? labels[account.id] ?? account.email
                    }
                    let history = store.codexPlanUtilizationHistories(forVisibleAccount: account)
                    let isActive = account.id == activeID
                    results.append(Self.makeItem(
                        id: "codex:\(account.id)",
                        provider: .codex,
                        providerName: meta.displayName,
                        accountLabel: label,
                        accentHex: accentHex,
                        snapshot: record?.snapshot,
                        errorMessage: record?.error,
                        isStale: record?.snapshot == nil || record?.error != nil,
                        isLiveActiveAccount: isActive,
                        histories: history,
                        store: store,
                        settings: settings,
                        now: now))
                }
                continue
            }

            // Multi-account token accounts (e.g., Antigravity multi-account).
            let tokenAccounts = settings.tokenAccounts(for: provider)
            if tokenAccounts.count > 1 {
                let cached = store.validTokenAccountSnapshots(provider: provider, accounts: tokenAccounts)
                let activeAccountID = settings.effectiveSelectedTokenAccount(for: provider)?.id
                for (index, account) in tokenAccounts.enumerated() {
                    let record = cached.first { $0.id == account.id }
                    let label = settings.hidePersonalInfo
                        ? CodexAccountSwitcherLabeling.tokenAccountLabel(
                            displayName: account.displayName,
                            ordinal: index + 1,
                            hidePersonalInfo: true)
                        : account.displayName
                    let history = store.planUtilizationHistorySelection(for: provider, account: account).histories
                    let isActive = account.id == activeAccountID
                    results.append(Self.makeItem(
                        id: "\(provider.rawValue):\(account.id.uuidString)",
                        provider: provider,
                        providerName: meta.displayName,
                        accountLabel: label,
                        accentHex: accentHex,
                        snapshot: record?.snapshot,
                        errorMessage: record?.error,
                        isStale: record?.snapshot == nil || record?.error != nil,
                        isLiveActiveAccount: isActive,
                        histories: history,
                        store: store,
                        settings: settings,
                        now: now))
                }
                continue
            }

            // Single-account provider.
            let snapshot = store.presentationSnapshot(for: provider)
            let history = store.planUtilizationHistorySelection(for: provider, readOnly: true).histories
            let rawEmail = snapshot?.accountEmail(for: provider)
            let email = rawEmail.map {
                PersonalInfoRedactor.redactEmail($0, isEnabled: settings.hidePersonalInfo)
            }
            let error = store.userFacingError(for: provider)
            results.append(Self.makeItem(
                id: provider.rawValue,
                provider: provider,
                providerName: meta.displayName,
                accountLabel: email,
                accentHex: accentHex,
                snapshot: snapshot,
                errorMessage: error,
                isStale: store.isStale(provider: provider) || error != nil,
                isLiveActiveAccount: true,
                histories: history,
                store: store,
                settings: settings,
                now: now))
        }

        return results
    }

    // swiftlint:disable:next function_parameter_count
    private static func makeItem(
        id: String,
        provider: UsageProvider,
        providerName: String,
        accountLabel: String?,
        accentHex: String,
        snapshot: UsageSnapshot?,
        errorMessage: String?,
        isStale: Bool,
        isLiveActiveAccount: Bool,
        histories: [PlanUtilizationSeriesHistory],
        store: UsageStore,
        settings: SettingsStore,
        now: Date) -> FloatingMonitorAccountItem
    {
        let meta = store.metadata(for: provider)
        let descriptor = ProviderDescriptorRegistry.descriptor(for: provider)
        let semantic = snapshot.map { descriptor.presentation.semanticWindows(snapshot: $0) }
        let labels = snapshot.map { descriptor.presentation.rateWindowLabels(metadata: meta, snapshot: $0) }

        let sessionWindow: RateWindow?
        let weeklyWindow: RateWindow?
        if provider == .antigravity {
            // Respect Antigravity's semantic cadence strictly; never substitute unrelated family pools.
            sessionWindow = semantic?.session?.measured
            weeklyWindow = semantic?.weekly?.measured
        } else {
            sessionWindow = semantic?.session?.measured ?? snapshot?.primary?.measured
            weeklyWindow = semantic?.weekly?.measured ?? snapshot?.secondary?.measured
        }

        let weeklyPace: UsagePace? = weeklyWindow.flatMap { window in
            if isLiveActiveAccount {
                return store.weeklyPace(
                    provider: provider,
                    window: window,
                    dataConfidence: snapshot?.dataConfidence ?? .unknown,
                    now: now)
            }
            guard descriptor.pace.allowsPace(dataConfidence: snapshot?.dataConfidence ?? .unknown),
                  window.remainingPercent > 0
            else { return nil }
            let resolved = descriptor.pace.resolvedResetWindowForPace(window)
            return UsagePace.weekly(
                window: resolved,
                now: now,
                workDays: settings.weeklyProgressWorkDays)
        }

        let sessionLane = sessionWindow.map { window in
            Self.makeLane(
                id: "\(id)-session",
                title: L(labels?.primary ?? meta.sessionLabel),
                window: window,
                pace: nil,
                isPrimarySession: true,
                now: now)
        }

        let weeklyLane = weeklyWindow.map { window in
            Self.makeLane(
                id: "\(id)-weekly",
                title: L(labels?.secondary ?? meta.weeklyLabel),
                window: window,
                pace: weeklyPace,
                isPrimarySession: false,
                now: now)
        }

        var extraLanes: [FloatingMonitorLane] = []
        let shownWindows = [sessionWindow, weeklyWindow].compactMap(\.self)
        if let tertiary = snapshot?.tertiary?.measured, !shownWindows.contains(tertiary) {
            extraLanes.append(Self.makeLane(
                id: "\(id)-tertiary",
                title: L(meta.opusLabel ?? "Monthly"),
                window: tertiary,
                pace: nil,
                isPrimarySession: false,
                now: now))
        }
        if let snapshot {
            for extra in descriptor.presentation.extraRateWindows(snapshot: snapshot) {
                guard let measured = extra.window.measured,
                      !shownWindows.contains(measured),
                      extraLanes.count < 2
                else { continue }
                extraLanes.append(Self.makeLane(
                    id: "\(id)-extra-\(extra.id)",
                    title: extra.title,
                    window: measured,
                    pace: nil,
                    isPrimarySession: false,
                    now: now))
            }
        }

        let burndownModel = Self.resolveBurndownModel(
            provider: provider,
            snapshot: snapshot,
            histories: histories,
            weeklyWindow: weeklyWindow,
            sessionWindow: sessionWindow,
            now: now)

        let redactedError = errorMessage.flatMap {
            PersonalInfoRedactor.redactEmails(in: $0, isEnabled: settings.hidePersonalInfo)
        }

        return FloatingMonitorAccountItem(
            id: id,
            provider: provider,
            providerName: providerName,
            accountLabel: accountLabel,
            planText: snapshot?.loginMethod(for: provider),
            accentHex: accentHex,
            sessionLane: sessionLane,
            weeklyLane: weeklyLane,
            extraLanes: extraLanes,
            burndownModel: burndownModel,
            lastUpdatedAt: snapshot?.updatedAt,
            errorMessage: redactedError,
            isStale: isStale)
    }

    private static func makeLane(
        id: String,
        title: String,
        window: RateWindow,
        pace: UsagePace?,
        isPrimarySession: Bool,
        now: Date) -> FloatingMonitorLane
    {
        let used = window.usedPercent.clamped(to: 0...100)
        let remaining = window.remainingPercent.clamped(to: 0...100)
        let isExhausted = remaining <= 0 && (window.resetsAt.map { $0 > now } ?? true)
        var paceSummary: String?
        var runOutSummary: String?
        if let pace {
            let absDelta = Int(abs(pace.deltaPercent).rounded())
            if absDelta <= 2 {
                paceSummary = L("On pace")
            } else if pace.deltaPercent < 0 {
                paceSummary = "+\(absDelta)% \(L("reserve"))"
            } else {
                paceSummary = "-\(absDelta)% \(L("fast"))"
            }
            if pace.willLastToReset {
                runOutSummary = L("Lasts to reset")
            } else if let eta = pace.etaSeconds, eta > 0 {
                let runOutDate = now.addingTimeInterval(eta)
                let countdown = UsageFormatter.resetCountdownDescription(from: runOutDate, now: now)
                runOutSummary = "\(L("Runs out")) \(countdown)"
            }
        }
        return FloatingMonitorLane(
            id: id,
            title: title,
            usedPercent: used,
            remainingPercent: remaining,
            resetsAt: window.resetsAt,
            resetDescription: window.resetDescription,
            paceDeltaPercent: pace?.deltaPercent,
            paceSummary: paceSummary,
            runOutSummary: runOutSummary,
            isExhausted: isExhausted,
            isPrimarySession: isPrimarySession)
    }

    static func resolveBurndownModel(
        provider: UsageProvider,
        snapshot: UsageSnapshot? = nil,
        histories: [PlanUtilizationSeriesHistory],
        weeklyWindow: RateWindow?,
        sessionWindow: RateWindow?,
        now: Date) -> QuotaBurndownModel?
    {
        if provider == .antigravity,
           UsageStore.antigravityHistoryUsesObservations(snapshot: snapshot, histories: histories)
        {
            return nil
        }

        let tolerance: Double = provider == .antigravity ? 2.5 : 0
        let paceDescriptor = ProviderDescriptorRegistry.descriptor(for: provider).pace
        let anchorDate = min(now, snapshot?.updatedAt ?? now)

        // Prefer matching live windows anchored at the current reading, enriched by same-cycle history.
        let liveCandidates: [(window: RateWindow, seriesNames: [PlanUtilizationSeriesName])] = [
            weeklyWindow.map { ($0, [.weekly, .antigravityClaudeGPTWeekly, .monthly]) },
            sessionWindow.map { ($0, [.session, .antigravityClaudeGPTSession]) },
        ].compactMap(\.self)

        for candidate in liveCandidates {
            let resolved = paceDescriptor.resolvedResetWindowForPace(candidate.window)
            let matchingEntries = candidate.seriesNames
                .compactMap { name in histories.first(where: { $0.name == name })?.entries }
                .first ?? []
            if let model = QuotaBurndownModel(
                window: resolved,
                now: anchorDate,
                samples: matchingEntries,
                usageDecreaseTolerance: tolerance)
            {
                return model
            }
        }

        return nil
    }
}
