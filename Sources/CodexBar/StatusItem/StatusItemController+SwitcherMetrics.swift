import CodexBarCore
import Foundation

extension StatusItemController {
    nonisolated static func pluginMeterPercents(snapshot: UsageSnapshot?, showUsed: Bool)
        -> (primary: Double?, secondary: Double?)
    {
        guard let snapshot, snapshot.primary != nil || snapshot.secondary != nil else {
            return (self.pluginSwitcherMetricPercent(snapshot: snapshot, showUsed: showUsed), nil)
        }
        let lanes = IconRemainingResolver.resolvedPercents(snapshot: snapshot, style: .combined, showUsed: showUsed)
        return (
            lanes.primary.map { min(100, max(0, $0)) },
            lanes.secondary.map { min(100, max(0, $0)) })
    }

    nonisolated static func pluginSwitcherMetricPercent(
        snapshot: UsageSnapshot?,
        showUsed: Bool,
        preference: MenuBarPercentWindowPreference = .automatic) -> Double?
    {
        guard let window = self.pluginMetricWindow(snapshot: snapshot, preference: preference) else { return nil }
        let used = min(100, max(0, window.usedPercent))
        return showUsed ? used : 100 - used
    }

    nonisolated static func pluginMetricWindow(
        snapshot: UsageSnapshot?,
        preference: MenuBarPercentWindowPreference = .automatic,
        now: Date = Date()) -> RateWindow?
    {
        let selected: RateWindow? = switch preference {
        case .session: snapshot?.primary
        case .weekly: snapshot?.secondary
        case .tertiary: snapshot?.tertiary
        case let .extra(id): snapshot?.extraRateWindows?.first { $0.id == id && $0.usageKnown }?.window
        case .automatic, .monthlyPlan: nil
        }
        let availableSelection = selected.flatMap {
            $0.usedPercent.isFinite && !$0.isSyntheticPlaceholder ? $0 : nil
        }
        if let availableSelection {
            return availableSelection
        }
        let windows = ([snapshot?.primary, snapshot?.secondary, snapshot?.tertiary].compactMap(\.self) +
            (snapshot?.extraRateWindows ?? []).filter(\.usageKnown).map(\.window))
            .filter { $0.usedPercent.isFinite && !$0.isSyntheticPlaceholder }
        if let fiveHour = windows.first(where: { $0.windowMinutes == 5 * 60 }) {
            let exhaustedCap = windows
                .filter { window in
                    guard let minutes = window.windowMinutes, minutes > 5 * 60 else { return false }
                    guard window.remainingPercent <= 0 else { return false }
                    return window.resetsAt.map { $0 > now } ?? true
                }
                .max { $0.usedPercent < $1.usedPercent }
            return exhaustedCap ?? fiveHour
        }
        return windows.first
    }

    nonisolated static func switcherWeeklyMetricPercent(
        for provider: UsageProvider,
        snapshot: UsageSnapshot?,
        showUsed: Bool,
        preference: MenuBarMetricPreference = .automatic,
        percentWindowPreference: MenuBarPercentWindowPreference? = nil,
        now: Date = Date()) -> Double?
    {
        guard !IconRemainingResolver.usesNeutralGlyph(provider: provider, snapshot: snapshot) else { return nil }
        let descriptor = ProviderDescriptorRegistry.descriptor(for: provider)
        // Shared layouts can carry another provider's named allowance.
        if case let .extra(id) = percentWindowPreference,
           descriptor.menuBarMetrics.namedExtras[id] != nil || MenuBarLayoutNamedExtra.isDynamicAntigravityQuota(
               id: id, provider: provider)
        {
            guard let named = MenuBarLayoutNamedExtra.projectedWindows(provider: provider, snapshot: snapshot)
                .first(where: { $0.id == id }),
                named.usageKnown, named.window.usedPercent.isFinite, !named.window.isSyntheticPlaceholder
            else { return nil }
            let used = min(100, max(0, named.window.usedPercent))
            return showUsed ? used : 100 - used
        }
        let presentation = descriptor.presentation
        let hasFiveHourWindow = [snapshot?.primary, snapshot?.secondary, snapshot?.tertiary]
            .compactMap(\.self)
            .contains { $0.windowMinutes == 5 * 60 && $0.usedPercent.isFinite && !$0.isSyntheticPlaceholder }
        let metric = preference == .monthlyPlan
            || (preference == .automatic && presentation.switcherUsesAutomaticMenuBarWindow && !hasFiveHourWindow)
            ? MenuBarMetricWindowResolver.rateWindow(
                preference: preference,
                provider: provider,
                snapshot: snapshot,
                supportsAverage: false,
                now: now)
            : nil
        let window: RateWindow? = if preference == .monthlyPlan {
            metric
        } else if provider == .mistral {
            nil
        } else if preference == .automatic,
                  let metric,
                  presentation.switcherUsesAutomaticMenuBarWindow,
                  !hasFiveHourWindow
        {
            metric
        } else {
            snapshot?.switcherWeeklyWindow(for: provider, showUsed: showUsed, now: now)
        }
        // Provider-specific by design: Claude's enterprise/extra-usage spend limit can be its only real metric.
        let displayWindow: RateWindow? = if let window, !window.isSyntheticPlaceholder {
            window
        } else if provider == .claude,
                  let snapshot,
                  let spendWindow = MenuBarMetricWindowResolver.claudeSpendLimitWindow(snapshot: snapshot),
                  snapshot.providerCost?.used.isFinite == true,
                  snapshot.providerCost?.limit.isFinite == true,
                  spendWindow.usedPercent.isFinite
        {
            spendWindow
        } else {
            window
        }
        if let displayWindow {
            return showUsed ? displayWindow.usedPercent : displayWindow.remainingPercent
        }
        guard preference == .automatic,
              let snapshot,
              let usedPercent = presentation.fallbackSwitcherUsedPercent(snapshot: snapshot),
              usedPercent.isFinite else { return nil }
        return showUsed ? usedPercent : max(0, 100 - usedPercent)
    }
}
