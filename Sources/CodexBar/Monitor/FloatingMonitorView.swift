import AppKit
import CodexBarCore
import SwiftUI

private struct FloatingMonitorDragSurface: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool {
            true
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            self.window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ nsView: DragView, context: Context) {}
}

@MainActor
struct FloatingMonitorView: View {
    @Bindable var model: FloatingMonitorModel
    let onClose: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let items = self.model.items(now: now)
            let selection = self.model.resolvedSelection(in: items)
            let activeItem: FloatingMonitorAccountItem? = switch selection {
            case .all:
                nil
            case let .account(id):
                items.first(where: { $0.id == id }) ?? items.first
            }
            let accentColor = activeItem.map { Self.color(for: $0.provider) } ?? Color.accentColor

            VStack(spacing: 0) {
                self.headerBar(accentColor: accentColor)

                if !items.isEmpty {
                    self.accountSwitcherStrip(items: items, selection: selection)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }

                Divider()
                    .opacity(0.45)

                if items.isEmpty {
                    self.emptyState
                } else if case .all = selection {
                    self.fleetView(items: items, now: now)
                } else if let activeItem {
                    self.focusedAccountView(item: activeItem, now: now)
                }
            }
            .background {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.ultraThinMaterial)
                    LinearGradient(
                        colors: [
                            accentColor.opacity(0.16),
                            accentColor.opacity(0.03),
                            .clear,
                        ],
                        startPoint: .top,
                        endPoint: .center)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.24),
                                accentColor.opacity(0.22),
                                Color.primary.opacity(0.10),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing),
                        lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .frame(minWidth: 310, minHeight: 210)
    }

    private func headerBar(accentColor: Color) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 7, height: 7)
                Text(L("UsageBar Monitor"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .allowsHitTesting(false)

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Button {
                    self.model.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                        .rotationEffect(.degrees(self.model.isRefreshing ? 360 : 0))
                        .animation(
                            self.model.isRefreshing
                                ? .linear(duration: 1).repeatForever(autoreverses: false)
                                : .default,
                            value: self.model.isRefreshing)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(L("Refresh all accounts"))
                .accessibilityLabel(L("Refresh"))

                Button {
                    self.model.density = self.model.density == .expanded ? .compact : .expanded
                } label: {
                    Image(systemName: self.model.density == .expanded
                        ? "rectangle.compress.vertical"
                        : "rectangle.expand.vertical")
                        .font(.caption.weight(.medium))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(self.model.density == .expanded ? L("Compact view") : L("Expanded view"))
                .accessibilityLabel(L("Toggle density"))

                Button {
                    self.model.isPinnedOnTop.toggle()
                } label: {
                    Image(systemName: self.model.isPinnedOnTop ? "pin.fill" : "pin")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(self.model.isPinnedOnTop ? accentColor : .secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(self.model.isPinnedOnTop ? L("Unpin from top") : L("Keep above other windows"))
                .accessibilityLabel(L("Pin on top"))

                Button {
                    self.model.onOpenAnalytics?()
                } label: {
                    Image(systemName: "chart.bar.doc.horizontal")
                        .font(.caption.weight(.medium))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(L("Open Usage Analytics"))
                .accessibilityLabel(L("Usage Analytics"))

                Button {
                    self.onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(L("Close Monitor"))
                .accessibilityLabel(L("Close"))
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(FloatingMonitorDragSurface())
    }

    private func accountSwitcherStrip(
        items: [FloatingMonitorAccountItem],
        selection: FloatingMonitorTarget) -> some View
    {
        MenuBarLayoutChipFlowLayout(spacing: 5) {
            self.switcherChip(
                title: L("All"),
                subtitle: "\(items.count)",
                dotColor: selection == .all ? .accentColor : .secondary,
                isSelected: selection == .all,
                isExhausted: false)
            {
                self.model.selectedTarget = .all
            }

            ForEach(items) { item in
                let isSelected = selection == .account(item.id)
                let pct = item.headlineLane.map {
                    "\(Int($0.displayPercent(showUsed: self.model.settings.usageBarsShowUsed).rounded()))%"
                }
                self.switcherChip(
                    title: item.shortChipTitle,
                    subtitle: item.isAnyLaneExhausted ? "×" : pct,
                    dotColor: Self.color(for: item.provider),
                    isSelected: isSelected,
                    isExhausted: item.isAnyLaneExhausted)
                {
                    self.model.selectedTarget = .account(item.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func switcherChip(
        title: String,
        subtitle: String?,
        dotColor: Color,
        isSelected: Bool,
        isExhausted: Bool,
        action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(isExhausted ? Color.red : dotColor)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption2.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isExhausted ? Color.red : .secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                Capsule(style: .continuous)
                    .fill(isSelected
                        ? dotColor.opacity(0.20)
                        : Color.primary.opacity(0.06))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        isSelected ? dotColor.opacity(0.55) : Color.primary.opacity(0.08),
                        lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }

    private func focusedAccountView(item: FloatingMonitorAccountItem, now: Date) -> some View {
        let color = Self.color(for: item.provider)
        let showUsed = self.model.settings.usageBarsShowUsed

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                // Hero header
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.providerName)
                                .font(.headline.weight(.semibold))
                            if let plan = item.planText, !plan.isEmpty {
                                Text(plan)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(color.opacity(0.14), in: Capsule())
                                    .foregroundStyle(color)
                            }
                        }
                        if let accountLabel = item.accountLabel, !accountLabel.isEmpty {
                            Text(accountLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer(minLength: 6)

                    if let headline = item.headlineLane {
                        VStack(alignment: .trailing, spacing: 2) {
                            if headline.isExhausted, let countdown = headline.countdownText(now: now) {
                                Text(countdown)
                                    .font(.system(.title2, design: .rounded, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.red)
                            } else {
                                Text("\(Int(headline.displayPercent(showUsed: showUsed).rounded()))%")
                                    .font(.system(.title2, design: .rounded, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(color)
                            }
                            Text(showUsed ? L("used") : L("remaining"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Segmented lane meters
                if !item.allLanes.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(item.allLanes) { lane in
                            self.laneMeterRow(lane: lane, tint: color, showUsed: showUsed, now: now)
                        }
                    }
                } else if let error = item.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Live Glide-Path Pace Chart in expanded mode
                if self.model.density == .expanded, let burndown = item.burndownModel {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Glide Path"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        GlidePathBurndownChartView(
                            model: burndown,
                            color: color,
                            height: 112,
                            compact: true,
                            interactiveHover: true,
                            referenceDate: now)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // Footer freshness
                if let updated = item.lastUpdatedAt {
                    HStack {
                        Text(UsageFormatter.updatedString(from: updated, now: now))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                        if item.isStale {
                            Text(L("Stale"))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func fleetView(items: [FloatingMonitorAccountItem], now: Date) -> some View {
        let showUsed = self.model.settings.usageBarsShowUsed

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 8) {
                ForEach(items) { item in
                    let color = Self.color(for: item.provider)
                    Button {
                        self.model.selectedTarget = .account(item.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.providerName)
                                    .font(.subheadline.weight(.semibold))
                                if let accountLabel = item.accountLabel, !accountLabel.isEmpty {
                                    Text(FloatingMonitorAccountItem.compactAccountLabel(accountLabel))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if let soonest = item.allLanes.first(where: \.isExhausted)
                                    ?? item.sessionLane
                                    ?? item.weeklyLane,
                                    let countdown = soonest.countdownText(now: now)
                                {
                                    Text(countdown)
                                        .font(.caption2.monospacedDigit().weight(.medium))
                                        .foregroundStyle(soonest.isExhausted ? Color.red : Color.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            (soonest.isExhausted ? Color.red : Color.primary).opacity(0.08),
                                            in: Capsule())
                                }
                            }

                            ForEach(item.allLanes.prefix(self.model.density == .compact ? 2 : 3)) { lane in
                                HStack(spacing: 8) {
                                    Text(lane.title)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 66, alignment: .leading)
                                        .lineLimit(1)
                                    UsageProgressBar(
                                        percent: lane.displayPercent(showUsed: showUsed),
                                        tint: lane.isExhausted ? .red : color,
                                        accessibilityLabel: lane.title)
                                    Text("\(Int(lane.displayPercent(showUsed: showUsed).rounded()))%")
                                        .font(.caption2.monospacedDigit().weight(.medium))
                                        .frame(width: 34, alignment: .trailing)
                                }
                            }
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(LinearGradient(
                                    colors: [color, color.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom))
                                .frame(width: 3)
                                .padding(.leading, 4)
                                .padding(.vertical, 6)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private func laneMeterRow(
        lane: FloatingMonitorLane,
        tint: Color,
        showUsed: Bool,
        now: Date) -> some View
    {
        let displayPercent = lane.displayPercent(showUsed: showUsed)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(lane.title)
                    .font(.caption.weight(.medium))
                Text("\(Int(displayPercent.rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(lane.isExhausted ? .red : .primary)
                Spacer(minLength: 4)
                if let countdown = lane.countdownText(now: now) {
                    Text(countdown)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(lane.isExhausted ? .red : .secondary)
                }
            }
            UsageProgressBar(
                percent: displayPercent,
                tint: lane.isExhausted ? .red : tint,
                accessibilityLabel: lane.title)
            if lane.paceSummary != nil || lane.runOutSummary != nil {
                HStack(spacing: 6) {
                    if let paceSummary = lane.paceSummary {
                        Text(paceSummary)
                            .foregroundStyle(self.paceColor(delta: lane.paceDeltaPercent))
                    }
                    if lane.paceSummary != nil, lane.runOutSummary != nil {
                        Text("·").foregroundStyle(.tertiary)
                    }
                    if let runOut = lane.runOutSummary {
                        Text(runOut).foregroundStyle(.secondary)
                    }
                }
                .font(.caption2.monospacedDigit())
                .lineLimit(1)
            }
        }
    }

    private func paceColor(delta: Double?) -> Color {
        guard let delta else { return .secondary }
        if abs(delta) <= 2 { return .secondary }
        return delta < 0 ? .green : .orange
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(L("No active providers yet"))
                .font(.subheadline.weight(.medium))
            Text(L("Enable providers in UsageBar Settings to monitor them here."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static func color(for provider: UsageProvider) -> Color {
        let accent = ProviderAccentPalette.color(for: provider)
        return Color(red: accent.red, green: accent.green, blue: accent.blue)
    }
}
