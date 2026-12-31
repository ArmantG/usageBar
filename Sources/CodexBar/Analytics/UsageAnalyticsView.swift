import AppKit
import Charts
import CodexBarCore
import SwiftUI

@MainActor
struct UsageAnalyticsView: View {
    @Bindable var model: UsageAnalyticsModel
    let onPopOutMonitor: @MainActor (FloatingMonitorTarget?) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let now = timeline.date
            let allFleet = self.model.allFleetItems(now: now)
            let filteredFleet = self.model.filteredFleetItems(from: allFleet)
            let group = self.model.activeCurrencyGroup
            let kpis = self.model.kpiData(fleetItems: filteredFleet, group: group, now: now)

            HStack(spacing: 0) {
                self.sidebar(allFleet: allFleet)
                    .frame(width: 220)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))

                Divider()

                VStack(spacing: 0) {
                    self.topControlBar
                    Divider()
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            switch self.model.selectedTab {
                            case .overview:
                                self.overviewContent(fleet: filteredFleet, group: group, kpis: kpis, now: now)
                            case .projects:
                                self.projectsContent(group: group)
                            case .models:
                                self.modelsContent(group: group)
                            case .sessions:
                                self.sessionsContent(group: group, now: now)
                            }
                        }
                        .padding(20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
            }
        }
        .onAppear {
            self.model.activate()
        }
        .onChange(of: self.model.configuration) { _, config in
            self.model.controller.update(configuration: config)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            self.model.controller.refreshDateWindow()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            self.model.controller.refreshDateWindow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            self.model.controller.refreshDateWindow()
            self.model.controller.refreshIfStale()
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    // MARK: - Sidebar & Top Controls

    private func sidebar(allFleet: [FloatingMonitorAccountItem]) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Analytics"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 2)

                    ForEach(UsageAnalyticsTab.allCases) { tab in
                        let isSelected = self.model.selectedTab == tab
                        Button {
                            self.model.selectedTab = tab
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: tab.systemImage)
                                    .font(.subheadline)
                                    .frame(width: 18, alignment: .center)
                                    .foregroundStyle(isSelected ? .white : .secondary)
                                Text(tab.title)
                                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .white : .primary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.accentColor)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Filter Provider"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 2)

                    let allSelected = self.model.selectedProviderFilter == nil
                    Button {
                        self.model.selectedProviderFilter = nil
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.grid.2x2")
                                .font(.caption)
                                .frame(width: 14, alignment: .center)
                                .foregroundStyle(.secondary)
                            Text(L("All Providers"))
                                .font(.subheadline.weight(allSelected ? .medium : .regular))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if allSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if allSelected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    let uniqueProviders = Array(Set(allFleet.map(\.provider))).sorted { $0.rawValue < $1.rawValue }
                    ForEach(uniqueProviders, id: \.self) { provider in
                        let color = Self.providerColor(provider)
                        let isSelected = self.model.selectedProviderFilter == provider.instanceID
                        Button {
                            self.model.selectedProviderFilter = isSelected ? nil : provider.instanceID
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(color)
                                    .frame(width: 8, height: 8)
                                    .frame(width: 14, alignment: .center)
                                Text(self.model.store.metadata(for: provider).displayName)
                                    .font(.subheadline.weight(isSelected ? .medium : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(color)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(color.opacity(0.13))
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
        }
    }

    private var topControlBar: some View {
        HStack(spacing: 10) {
            Picker(L("Time range"), selection: self.periodBinding) {
                Text(spendDashboardDayRangeText(7)).tag(CostReportingPeriod.rolling(days: 7))
                Text(spendDashboardDayRangeText(30)).tag(CostReportingPeriod.rolling(days: 30))
                Text(spendDashboardDayRangeText(90)).tag(CostReportingPeriod.rolling(days: 90))
                Text(L("Month to date")).tag(CostReportingPeriod.monthToDate)
                Text(L("All")).tag(CostReportingPeriod.allTime)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()

            if self.model.currencyGroups.count > 1 {
                Picker(L("Currency"), selection: self.currencyBinding) {
                    ForEach(self.model.currencyGroups) { group in
                        Text(group.currencyCode).tag(group.currencyCode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }

            Spacer(minLength: 8)

            if self.model.selectedTab != .overview {
                TextField(L("Filter…"), text: self.$model.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 110, idealWidth: 150, maxWidth: 180)
            }

            Button {
                self.onPopOutMonitor(.all)
            } label: {
                Label(L("Monitor"), systemImage: "macwindow.on.rectangle")
            }
            .fixedSize()

            Button {
                self.model.refreshAll()
            } label: {
                if self.model.controller.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Label(L("Refresh"), systemImage: "arrow.clockwise")
                }
            }
            .fixedSize()
            .disabled(self.model.controller.isRefreshing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private var periodBinding: Binding<CostReportingPeriod> {
        Binding(
            get: { self.model.controller.selectedPeriod },
            set: { period in
                self.model.scrubbedDay = nil
                self.model.scrubbedHour = nil
                self.model.controller.selectDay(nil)
                self.model.controller.selectPeriod(period)
            })
    }

    private var currencyBinding: Binding<String> {
        Binding(
            get: { self.model.activeCurrencyGroup?.currencyCode ?? "" },
            set: { code in
                self.model.selectedCurrencyCode = code
                self.model.scrubbedDay = nil
                self.model.scrubbedHour = nil
            })
    }

    // MARK: - Overview & Glide Paths

    private func overviewContent(
        fleet: [FloatingMonitorAccountItem],
        group: SpendDashboardModel.CurrencyGroup?,
        kpis: UsageAnalyticsKPIData,
        now: Date) -> some View
    {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                spacing: 12)
            {
                let spendSubtitle = group.map { "\($0.currencyCode) · \($0.coveredDayCount)d covered" }
                    ?? L("Local estimate")
                self.kpiCard(
                    title: L("Total Spend"),
                    value: kpis.totalSpendText,
                    subtitle: spendSubtitle,
                    accent: .blue)
                self.kpiCard(
                    title: L("Total Tokens"),
                    value: kpis.totalTokensText,
                    subtitle: "\(kpis.liveSessionsCount) \(L("live sessions"))",
                    accent: .purple)
                self.kpiCard(
                    title: L("Accounts Ready"),
                    value: kpis.accountsReadyText,
                    subtitle: kpis.exhaustedCount > 0
                        ? "\(kpis.exhaustedCount) \(L("exhausted"))"
                        : L("All active lanes healthy"),
                    accent: kpis.exhaustedCount > 0 ? .orange : .green)
                self.kpiCard(
                    title: L("Soonest Reset"),
                    value: kpis.soonestResetCountdown ?? "—",
                    subtitle: kpis.soonestResetTitle ?? L("No upcoming reset"),
                    accent: .teal)
            }

            if let group, !group.dailySummaries.isEmpty {
                self.scrubbableActivityPanel(group: group)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("Live Glide Paths & Run-Out Forecasts"))
                        .font(.headline)
                    Spacer()
                    Text("\(fleet.count) \(L("tracked accounts"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if fleet.isEmpty {
                    self.emptyCard(L("No active provider accounts available."))
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 14)],
                        spacing: 14)
                    {
                        ForEach(fleet) { item in
                            self.fleetGlidePathCard(item: item, now: now)
                        }
                    }
                }
            }
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(accent.opacity(0.85))
                .frame(width: 3)
                .padding(.leading, 4)
                .padding(.vertical, 10)
        }
    }

    private func scrubbableActivityPanel(group: SpendDashboardModel.CurrencyGroup) -> some View {
        let filteredHourly = self.model.filteredHourlyPoints(in: group)
        let showsHourly = group.selectedDay != nil && !filteredHourly.isEmpty
        let readout: UsageAnalyticsScrubReadout? = if showsHourly {
            self.model.scrubbedHour.flatMap {
                UsageAnalyticsModel.scrubReadout(
                    forHour: $0,
                    in: group,
                    providerFilter: self.model.selectedProviderFilter)
            }
        } else {
            self.model.scrubbedDay.flatMap {
                UsageAnalyticsModel.scrubReadout(
                    forDay: $0,
                    in: group,
                    providerFilter: self.model.selectedProviderFilter)
            }
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    if showsHourly, let selectedDay = group.selectedDay {
                        Text("\(L("Hourly Activity")) · \(spendDashboardLedgerDateText(selectedDay, timeZone: group.timeZone))")
                            .font(.headline)
                    } else {
                        Text(L("Daily Activity & Spend Scrubber"))
                            .font(.headline)
                    }
                    if let readout {
                        HStack(spacing: 8) {
                            Text(readout.title).fontWeight(.semibold)
                            Text(readout.costText).monospacedDigit()
                            if let tokens = readout.tokensText {
                                Text("· \(tokens)").foregroundStyle(.secondary)
                            }
                            ForEach(Array(readout.providerBreakdown.enumerated()), id: \.offset) { _, row in
                                Text("· \(row.name) \(row.costText)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                        .lineLimit(1)
                    } else {
                        Text(showsHourly
                            ? L("Hover across hours to inspect spend breakdown.")
                            : L("Hover to scrub daily spend and tokens; click a day to drill into hours."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if group.selectedDay != nil {
                    Button(L("Back to Daily")) {
                        self.model.scrubbedHour = nil
                        self.model.controller.selectDay(nil)
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            if showsHourly {
                self.hourlyChart(points: filteredHourly)
            } else {
                self.dailyChart(points: self.model.filteredDailyPoints(in: group))
            }
        }
        .padding(16)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func dailyChart(points: [SpendDashboardModel.DailyPoint]) -> some View {
        Chart {
            ForEach(points) { point in
                BarMark(
                    x: .value("Day", point.day, unit: .day),
                    yStart: .value("Start", point.stackStart),
                    yEnd: .value("End", point.stackEnd))
                    .foregroundStyle(Self.providerColor(point.provider.firstPartyProvider ?? .codex))
                    .cornerRadius(3)
            }
            if let scrubbedDay = self.model.scrubbedDay {
                RuleMark(x: .value("Selected", scrubbedDay, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            guard let plotFrame = proxy.plotFrame else { return }
                            let x = location.x - geo[plotFrame].origin.x
                            if let date: Date = proxy.value(atX: x) {
                                self.model.scrubbedDay = date
                            }
                        case .ended:
                            self.model.scrubbedDay = nil
                        }
                    }
                    .onTapGesture {
                        if let day = self.model.scrubbedDay {
                            self.model.scrubbedHour = nil
                            self.model.controller.selectDay(day)
                        }
                    }
            }
        }
        .frame(height: 185)
    }

    private func hourlyChart(points: [SpendDashboardModel.HourlyPoint]) -> some View {
        Chart {
            ForEach(points) { point in
                BarMark(
                    x: .value("Hour", point.hour, unit: .hour),
                    yStart: .value("Start", point.stackStart),
                    yEnd: .value("End", point.stackEnd))
                    .foregroundStyle(Self.providerColor(point.provider.firstPartyProvider ?? .codex))
                    .cornerRadius(3)
            }
            if let scrubbedHour = self.model.scrubbedHour {
                RuleMark(x: .value("Selected", scrubbedHour, unit: .hour))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(location):
                            guard let plotFrame = proxy.plotFrame else { return }
                            let x = location.x - geo[plotFrame].origin.x
                            if let date: Date = proxy.value(atX: x) {
                                self.model.scrubbedHour = date
                            }
                        case .ended:
                            self.model.scrubbedHour = nil
                        }
                    }
            }
        }
        .frame(height: 185)
    }

    private func fleetGlidePathCard(item: FloatingMonitorAccountItem, now: Date) -> some View {
        let color = Self.providerColor(item.provider)
        let showUsed = self.model.settings.usageBarsShowUsed

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.providerName)
                            .font(.subheadline.weight(.semibold))
                        if let plan = item.planText, !plan.isEmpty {
                            Text(plan)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(color.opacity(0.14), in: Capsule())
                                .foregroundStyle(color)
                        }
                    }
                    if let account = item.accountLabel, !account.isEmpty {
                        Text(account)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                Button {
                    self.onPopOutMonitor(.account(item.id))
                } label: {
                    Image(systemName: "macwindow.on.rectangle")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help(L("Watch this account in Floating Monitor"))
            }

            if let burndown = item.burndownModel {
                GlidePathBurndownChartView(
                    model: burndown,
                    color: color,
                    height: 124,
                    compact: false,
                    interactiveHover: true,
                    referenceDate: now)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(item.allLanes.prefix(3)) { lane in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(lane.title).font(.caption.weight(.medium))
                                Spacer()
                                Text("\(Int(lane.displayPercent(showUsed: showUsed).rounded()))%")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                if let countdown = lane.countdownText(now: now) {
                                    Text("· \(countdown)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(lane.isExhausted ? .red : .secondary)
                                }
                            }
                            UsageProgressBar(
                                percent: lane.displayPercent(showUsed: showUsed),
                                tint: lane.isExhausted ? .red : color,
                                accessibilityLabel: lane.title)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(LinearGradient(
                    colors: [color, color.opacity(0.42)],
                    startPoint: .top,
                    endPoint: .bottom))
                .frame(width: 3)
                .padding(.leading, 5)
                .padding(.vertical, 10)
        }
    }

    // MARK: - Projects Tab

    private func projectsContent(group: SpendDashboardModel.CurrencyGroup?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("Project Breakdown"))
                    .font(.headline)
                Spacer()
                Toggle(L("Include independent chats"), isOn: self.$model.showIndependentChats)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if let group {
                let rows = self.model.filteredProjects(in: group)
                if rows.isEmpty {
                    self.emptyCard(L("No project usage recorded for the selected range."))
                } else {
                    let scaleByCost = rows.contains { ($0.totalCost ?? 0) > 0 }
                    let maxMetric = rows
                        .compactMap { scaleByCost ? $0.totalCost : $0.totalTokens.map(Double.init) }
                        .max() ?? 1
                    VStack(spacing: 8) {
                        ForEach(rows) { row in
                            let metric = scaleByCost ? (row.totalCost ?? 0) : Double(row.totalTokens ?? 0)
                            let fraction = maxMetric > 0 ? (metric / maxMetric).clamped(to: 0...1) : 0
                            let color = Self.providerColor(row.provider.firstPartyProvider ?? .codex)
                            let displayName = self.model.settings.hidePersonalInfo
                                ? L("Project #%d", row.rank)
                                : row.projectName
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text("#\(row.rank)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, alignment: .leading)
                                    Text(displayName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    Text(row.providerName)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(color.opacity(0.14), in: Capsule())
                                        .foregroundStyle(color)
                                    Spacer()
                                    Text(spendDashboardMetricText(
                                        cost: row.totalCost,
                                        tokens: row.totalTokens,
                                        currencyCode: group.currencyCode,
                                        costIsLowerBound: row.isLowerBound,
                                        tokensAreLowerBound: row.isLowerBound))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                UsageProgressBar(
                                    percent: fraction * 100,
                                    tint: color,
                                    accessibilityLabel: displayName)
                            }
                            .padding(12)
                            .background(
                                Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            } else {
                self.emptyCard(L("Enable local cost tracking in Settings to inspect project breakdowns."))
            }
        }
    }

    // MARK: - Models & Token Mix Tab

    private func modelsContent(group: SpendDashboardModel.CurrencyGroup?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let group {
                let slices = self.model.tokenMixSlices(in: group)
                let ioSlices = slices.filter { $0.primaryIOShare != nil }
                if !slices.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(L("Token Mix"))
                                .font(.headline)
                            Spacer()
                            if let savings = group.cacheSavings, savings.isDisplayable {
                                Text(spendDashboardCacheSavingsText(savings, currencyCode: group.currencyCode))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .help(spendDashboardCacheSavingsHelp(savings))
                            }
                        }

                        if !ioSlices.isEmpty {
                            GeometryReader { geo in
                                HStack(spacing: 2) {
                                    ForEach(ioSlices) { slice in
                                        let share = slice.primaryIOShare ?? 0
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Self.tokenMixColor(slice.kind))
                                            .frame(width: max(4, geo.size.width * share))
                                    }
                                }
                            }
                            .frame(height: 12)
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 150), spacing: 10)],
                            alignment: .leading,
                            spacing: 6)
                        {
                            ForEach(slices) { slice in
                                let tokenLabel = UsageFormatter.tokenCountString(slice.tokens)
                                let pctSuffix = slice.primaryIOShare.map { " (\(Int(($0 * 100).rounded()))%)" } ?? ""
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(Self.tokenMixColor(slice.kind))
                                        .frame(width: 7, height: 7)
                                    Text("\(slice.label) \(tokenLabel)\(pctSuffix)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                let rows = self.model.filteredModels(in: group)
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Model Breakdown"))
                        .font(.headline)
                    if rows.isEmpty {
                        self.emptyCard(L("No model breakdown data for this range."))
                    } else {
                        let scaleByCost = rows.contains { ($0.totalCost ?? 0) > 0 }
                        let maxVal = rows
                            .compactMap { scaleByCost ? $0.totalCost : $0.totalTokens.map(Double.init) }
                            .max() ?? 1
                        VStack(spacing: 8) {
                            ForEach(rows) { row in
                                let value = scaleByCost ? (row.totalCost ?? 0) : Double(row.totalTokens ?? 0)
                                let fraction = maxVal > 0 ? (value / maxVal).clamped(to: 0...1) : 0
                                let color = Self.providerColor(row.provider.firstPartyProvider ?? .codex)
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text("#\(row.rank)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 28, alignment: .leading)
                                        Text(row.modelName)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Text(row.providerName)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(color.opacity(0.14), in: Capsule())
                                            .foregroundStyle(color)
                                        Spacer()
                                        Text(spendDashboardMetricText(
                                            cost: row.totalCost,
                                            tokens: row.totalTokens,
                                            currencyCode: group.currencyCode,
                                            incompleteRequestCount: row.incompleteRequestCount))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    UsageProgressBar(
                                        percent: fraction * 100,
                                        tint: color,
                                        accessibilityLabel: row.modelName)
                                }
                                .padding(12)
                                .background(
                                    Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
            } else {
                self.emptyCard(L("Enable local cost tracking in Settings to inspect model and token breakdowns."))
            }
        }
    }

    // MARK: - Sessions & Subagents Tab

    private func sessionsContent(group: SpendDashboardModel.CurrencyGroup?, now: Date) -> some View {
        let sessions = self.model.mergedSessions(in: group, now: now)
        let subagentCount = sessions.count(where: \.isSubagent)
        let liveCount = sessions.count(where: \.isLive)
        let subtitle = "\(sessions.count) \(L("total")) · \(liveCount) \(L("live")) · \(subagentCount) \(L("subagents"))"

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Sessions & Subagents"))
                        .font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(L("Subagents only"), isOn: self.$model.showSubagentsOnly)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if sessions.isEmpty {
                self.emptyCard(L("No sessions or subagent runs matched the current filter."))
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(sessions.prefix(60)) { session in
                        let color = Self.providerColor(session.provider.firstPartyProvider ?? .codex)
                        let statusDotColor: Color = if session.isActiveLive {
                            .green
                        } else if session.isLive {
                            .teal
                        } else {
                            color.opacity(0.5)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(statusDotColor)
                                    .frame(width: 8, height: 8)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(session.title)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        if session.isActiveLive {
                                            self.tagBadge(L("LIVE"), color: .green)
                                        }
                                        if session.isSubagent {
                                            self.tagBadge(L("SUBAGENT"), color: .purple)
                                        }
                                        self.tagBadge(session.providerName, color: color)
                                    }
                                    HStack(spacing: 6) {
                                        if let project = session.projectName {
                                            Text(project)
                                        }
                                        if let modelName = session.modelName {
                                            Text("· \(modelName)")
                                        }
                                        Text("· \(UsageFormatter.updatedString(from: session.lastActivity, now: now))")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if let group, session.totalCost != nil || session.totalTokens != nil {
                                    Text(spendDashboardMetricText(
                                        cost: session.totalCost,
                                        tokens: session.totalTokens,
                                        currencyCode: group.currencyCode))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if let toolSource = session.toolActivitySource, let group {
                                SpendSessionToolActivityView(
                                    source: toolSource,
                                    lastActivity: session.lastActivity,
                                    range: spendToolActivityRange(group: group),
                                    timeZone: group.timeZone,
                                    hidePersonalInfo: self.model.settings.hidePersonalInfo)
                            }
                        }
                        .padding(12)
                        .background(
                            Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private func tagBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func emptyCard(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(28)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private static func providerColor(_ provider: UsageProvider) -> Color {
        let accent = ProviderAccentPalette.color(for: provider)
        return Color(red: accent.red, green: accent.green, blue: accent.blue)
    }

    private static func tokenMixColor(_ kind: UsageAnalyticsTokenMixSlice.Kind) -> Color {
        switch kind {
        case .input: .blue
        case .output: .green
        case .cacheRead: .teal
        case .cacheCreation: .orange
        case .reasoning: .purple
        }
    }
}
