import CodexBarCore
import Foundation

struct MenuBarLayoutResetText: Hashable {
    let value: String?

    init(window: MenuBarLayoutRenderWindow?, provider: ProviderInstanceID, now: Date, absolute: Bool) {
        let metadata = provider.firstPartyProvider.map { ProviderDescriptorRegistry.descriptor(for: $0).metadata }
        // Balance-only providers keep their documented legacy reset-token balance aliases.
        let fallback = metadata?.usesDetailBackedWindow == true && metadata?.balanceOnly != true ? nil : window?
            .resetDescription
        self.value = window?.resetsAt.map { date in
            absolute
                ? UsageFormatter.resetDescription(from: date, now: now)
                : UsageFormatter.resetCountdownDescription(from: date, now: now)
        } ?? fallback
    }
}

extension MenuBarLayoutRenderer {
    static func resetWindow(
        for token: MenuBarLayoutToken,
        data: MenuBarLayoutRenderData) -> MenuBarLayoutRenderWindow?
    {
        if case let .extraResetCountdown(id) = token {
            guard let window = data.extraWindow(id)?.window, window.resetsAt != nil else { return nil }
            return window
        }
        return token.resetWindow.flatMap { self.window($0, data: data) }
    }

    static func window(
        _ percentWindow: PercentWindow,
        data: MenuBarLayoutRenderData)
        -> MenuBarLayoutRenderWindow?
    {
        switch percentWindow {
        case .session: data.session
        case .weekly: data.weekly
        case .scopedWeekly: data.scopedWeekly
        case .automatic: data.automatic
        case .spend: data.spend
        }
    }

    static func renderExtraResetCountdown(
        id: String,
        item: MenuBarLayoutToken,
        data: MenuBarLayoutRenderData,
        style: TokenStyle,
        options: MenuBarLayoutRenderOptions)
        -> (value: NSAttributedString, accessibilityText: String?)
    {
        let value = MenuBarLayoutResetText(
            window: Self.resetWindow(for: item, data: data),
            provider: data.provider,
            now: options.now,
            absolute: false).value
        return self.textToken(
            value ?? "",
            accessibilityText: value.map { L("%@: %@", data.extraTitle(id) ?? L("Usage"), $0) },
            attributes: style.attributes)
    }

    static func renderResetItem(
        _ item: MenuBarLayoutToken,
        data: MenuBarLayoutRenderData,
        style: TokenStyle,
        options: MenuBarLayoutRenderOptions)
        -> (value: NSAttributedString, accessibilityText: String?)
    {
        let window = item.resetWindow ?? .automatic
        let qualified = item != .resetCountdown && item != .resetAbsolute
        let label = qualified ? Self.windowAccessibilityLabel(window, data: data) : L("Resets")
        let value = MenuBarLayoutResetText(
            window: Self.window(window, data: data),
            provider: data.provider,
            now: options.now,
            absolute: item.resetIsAbsolute).value
        return self.optionalTextToken(
            value,
            unavailableLabel: qualified ? L(
                "%@ unavailable",
                item.editorLabel(provider: data.provider.firstPartyProvider))
                : (item.resetIsAbsolute ? L("Reset time unavailable") : L("Reset countdown unavailable")),
            accessibilityText: value.map { qualified ? L("%@: %@", label, $0) : "\(label) \($0)" },
            attributes: style.attributes)
    }
}
