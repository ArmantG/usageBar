import CodexBarCore
import SwiftUI

@MainActor
struct QuotaBurndownChartMenuView: View {
    private struct Series: Identifiable {
        let id: String
        let title: String
        let model: QuotaBurndownModel
        let lastKnownUsageMessage: String
    }

    private let series: [Series]
    private let width: CGFloat
    private let color: Color
    private let referenceDate: Date

    @State private var selectedSeriesID: String?

    init(
        provider: UsageProvider,
        histories: [PlanUtilizationSeriesHistory],
        snapshot: UsageSnapshot? = nil,
        width: CGFloat,
        referenceDate: Date = Date())
    {
        // Provider-specific by design: Antigravity reports same-reset corrections as large as 2.27 percentage points.
        let usageDecreaseTolerance: Double = provider == .antigravity ? 2.5 : 0
        // Cadence-less pool observations cannot render a burndown curve.
        let usesObservations = provider == .antigravity && UsageStore.antigravityHistoryUsesObservations(
            snapshot: snapshot, histories: histories)
        let visible = usesObservations
            ? []
            : PlanUtilizationHistoryChartMenuView.visibleSeries(
                histories: histories, provider: provider, snapshot: nil)
        self.series = visible.compactMap { series in
            let history = series.history
            guard [.session, .weekly, .monthly, .opus, .antigravityClaudeGPTSession, .antigravityClaudeGPTWeekly]
                .contains(history.name),
                let latest = history.entries.last,
                let reset = latest.resetsAt,
                latest.capturedAt <= referenceDate,
                reset > referenceDate
            else { return nil }
            let window = ProviderDescriptorRegistry.descriptor(for: provider).pace.resolvedResetWindowForPace(
                RateWindow(
                    usedPercent: latest.usedPercent,
                    windowMinutes: history.windowMinutes,
                    resetsAt: reset,
                    resetDescription: nil))
            guard let model = QuotaBurndownModel(
                history: history,
                window: window,
                now: latest.capturedAt,
                usageDecreaseTolerance: usageDecreaseTolerance)
            else { return nil }
            return Series(
                id: series.id,
                title: series.title,
                model: model,
                lastKnownUsageMessage: LastKnownUsagePresentation.message(
                    capturedAt: latest.capturedAt,
                    now: referenceDate))
        }
        self.width = width
        let accent = ProviderAccentPalette.color(for: provider)
        self.color = Color(red: accent.red, green: accent.green, blue: accent.blue)
        self.referenceDate = referenceDate
    }

    var body: some View {
        let selected = self.series.first(where: { $0.id == self.selectedSeriesID }) ?? self.series.first

        VStack(alignment: .leading, spacing: 10) {
            if self.series.count > 1 {
                Picker(selection: Binding(
                    get: { selected?.id ?? "" },
                    set: { self.selectedSeriesID = $0 }))
                {
                    ForEach(self.series) { series in
                        Text(series.title).tag(series.id)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(self.series.count > 3 ? .small : .regular)
            }

            if let selected {
                GlidePathBurndownChartView(
                    model: selected.model,
                    color: self.color,
                    referenceDate: self.referenceDate)
                    .id(selected.id)
                Text(selected.lastKnownUsageMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("No data"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 146)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minWidth: self.width, maxWidth: .infinity, alignment: .topLeading)
        .codexBarLocalized()
    }

    var hasSeries: Bool {
        !self.series.isEmpty
    }

    #if DEBUG
    var _seriesTitlesForTesting: [String: String] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.title) })
    }

    var _seriesSampleCountsForTesting: [String: Int] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.model.samples.count) })
    }

    var _seriesLastKnownMessagesForTesting: [String: String] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.lastKnownUsageMessage) })
    }

    var _seriesStartsForTesting: [String: Date] {
        Dictionary(uniqueKeysWithValues: self.series.map { ($0.id, $0.model.start) })
    }

    var _seriesRemainingForTesting: [String: Double] {
        Dictionary(uniqueKeysWithValues: self.series.compactMap { series in
            series.model.samples.last.map { (series.id, $0.remainingPercent) }
        })
    }
    #endif
}
