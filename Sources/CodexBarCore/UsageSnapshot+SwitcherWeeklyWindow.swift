import Foundation

extension UsageSnapshot {
    private static let switcherSessionWindowMinutes = 5 * 60

    public func switcherWeeklyWindow(
        for provider: UsageProvider,
        showUsed: Bool,
        now: Date = Date()) -> RateWindow?
    {
        let presentation = ProviderDescriptorRegistry.descriptor(for: provider).presentation
        if presentation.hasCustomSwitcherWindow {
            return presentation.switcherWindow(snapshot: self, now: now)
        }

        let validPrimary = Self.validSwitcherWindow(self.primary)
        let validSecondary = Self.validSwitcherWindow(self.secondary)
        let validTertiary = Self.validSwitcherWindow(self.tertiary)

        // Keep provider-specific non-session fallbacks when no 5-hour session lane applies.
        switch provider {
        case .factory:
            if let fiveHour = self.switcherFiveHourAvailabilityWindow(
                for: provider,
                primary: validPrimary,
                secondary: validSecondary,
                tertiary: validTertiary,
                now: now)
            {
                return fiveHour
            }
            return validSecondary ?? validPrimary
        case .perplexity:
            return self.automaticPerplexityWindow()
        case .cursor:
            // Cursor: fall back to on-demand budget when the included plan is exhausted (only in
            // "show remaining" mode). The secondary/tertiary lanes are Total/Auto/API breakdowns,
            // not extra capacity, so they should not replace the remaining paid quota indicator.
            if !showUsed,
               let primary = validPrimary,
               primary.remainingPercent <= 0,
               let providerCost = self.providerCost,
               providerCost.limit > 0
            {
                return providerCost.spendLimitWindow
            }
            return validPrimary ?? validSecondary
        default:
            break
        }

        if let fiveHour = self.switcherFiveHourAvailabilityWindow(
            for: provider,
            primary: validPrimary,
            secondary: validSecondary,
            tertiary: validTertiary,
            now: now)
        {
            return fiveHour
        }

        return validPrimary ?? validSecondary ?? validTertiary
    }

    private func switcherFiveHourAvailabilityWindow(
        for provider: UsageProvider,
        primary: RateWindow?,
        secondary: RateWindow?,
        tertiary: RateWindow?,
        now: Date) -> RateWindow?
    {
        let standardWindows = [primary, secondary, tertiary].compactMap(\.self)
        guard let sessionWindow = (primary?.windowMinutes == Self.switcherSessionWindowMinutes ? primary : nil)
            ?? standardWindows.first(where: { $0.windowMinutes == Self.switcherSessionWindowMinutes })
        else {
            return nil
        }

        // Claude's Sonnet/Opus tertiary is a model-specific carve-out rather than an account-wide cap;
        // only account-level longer lanes should zero out the 5-hour switcher bar when exhausted.
        let longerCandidates: [RateWindow] = switch provider {
        case .claude:
            [secondary].compactMap(\.self)
        default:
            [secondary, tertiary].compactMap(\.self)
        }
        if let exhaustedCap = longerCandidates
            .filter({ window in
                guard let minutes = window.windowMinutes,
                      minutes > Self.switcherSessionWindowMinutes
                else { return false }
                guard window.remainingPercent <= 0 else { return false }
                return window.resetsAt.map { $0 > now } ?? true
            })
            .max(by: { $0.usedPercent < $1.usedPercent })
        {
            return exhaustedCap
        }

        return sessionWindow
    }

    private static func validSwitcherWindow(_ window: RateWindow?) -> RateWindow? {
        guard let window, window.usedPercent.isFinite, !window.isSyntheticPlaceholder else { return nil }
        return window
    }
}
