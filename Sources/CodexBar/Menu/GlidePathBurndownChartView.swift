import Charts
import CodexBarCore
import SwiftUI

@MainActor
struct GlidePathBurndownChartView: View {
    let model: QuotaBurndownModel
    let color: Color
    var height: CGFloat = 130
    var compact: Bool = false
    var interactiveHover: Bool = true
    var referenceDate: Date = .init()

    @State private var hovered: QuotaBurndownModel.Sample?

    var body: some View {
        VStack(alignment: .leading, spacing: self.compact ? 4 : 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    self.status
                    Spacer(minLength: 2)
                    self.outlook
                }
                VStack(alignment: .leading, spacing: 3) {
                    self.status
                    self.outlook
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)

            self.chart
                .frame(height: self.height)
                .accessibilityLabel(L("Usage remaining"))
            self.footer
        }
    }

    private var badge: (text: String, color: Color) {
        switch self.model.forecastStatus {
        case .exhausted: (L("Exhausted"), .red)
        case .onTrack: (L("On pace"), .teal)
        case let .ahead(reserve): (L("+%d%% reserve", Int(reserve.rounded())), .green)
        case let .burningFast(deficit, _): (L("-%d%% fast", Int(deficit.rounded())), .orange)
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            if let remaining = self.model.currentRemainingPercent {
                Text(L("%d%% left", Int(remaining.rounded())))
                    .font(self.compact ? .callout.bold() : .headline)
                    .monospacedDigit()
            }
            Text(self.badge.text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(self.badge.color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(self.badge.color.opacity(0.13), in: Capsule())
        }
    }

    private var outlook: some View {
        Group {
            if let date = self.model.projectedRunOutAt {
                Text(L("Runs out %@", UsageFormatter.resetDescription(from: date, now: self.referenceDate)))
                    .foregroundStyle(.orange)
            } else if self.model.forecastStatus == .exhausted {
                Text(L(
                    "Resets %@",
                    UsageFormatter.resetCountdownDescription(from: self.model.reset, now: self.referenceDate)))
                    .foregroundStyle(.secondary)
            } else if let reserve = self.model.projectedRemainingAtReset {
                Text(L("Lasts · ~%d%% left", Int(reserve.rounded())))
                    .foregroundStyle(.secondary)
            }
        }
        .font(self.compact ? .caption2 : .caption)
        .monospacedDigit()
    }

    private var chart: some View {
        Chart {
            ForEach(self.model.samples, id: \.date) { sample in
                AreaMark(
                    x: .value("Time", sample.date),
                    y: .value(L("Usage remaining"), sample.remainingPercent))
                    .interpolationMethod(.linear)
                    .foregroundStyle(LinearGradient(
                        colors: [self.color.opacity(0.20), self.color.opacity(0.01)],
                        startPoint: .top, endPoint: .bottom))
            }
            self.line(self.model.ideal, name: L("Even pace"), color: .secondary.opacity(0.7),
                      stroke: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            self.line(self.model.samples, name: L("Observed"), color: self.color,
                      stroke: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            self.line(self.model.projected, name: L("Forecast"),
                      color: self.model.projectedRunOutAt == nil ? .green : .orange,
                      stroke: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2, 3]))
            if let current = self.model.samples.last {
                PointMark(x: .value("Time", current.date), y: .value(L("Usage remaining"), current.remainingPercent))
                    .symbolSize(55)
                    .foregroundStyle(self.color.opacity(0.24))
                    .accessibilityHidden(true)
                PointMark(x: .value("Time", current.date), y: .value(L("Usage remaining"), current.remainingPercent))
                    .symbolSize(24)
                    .foregroundStyle(self.color)
            }
            if let runOut = self.model.projectedRunOutAt {
                RuleMark(x: .value(L("Runs out"), runOut))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(.orange.opacity(0.5))
                PointMark(x: .value(L("Runs out"), runOut), y: .value(L("Usage remaining"), 0.0))
                    .symbol { Circle().stroke(.orange, lineWidth: 1.6).frame(width: 7, height: 7) }
            }
            if let hovered = self.hovered {
                RuleMark(x: .value("Time", hovered.date))
                    .lineStyle(StrokeStyle(lineWidth: 0.8))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: self.model.start...self.model.reset)
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                if !self.compact, let percent = value.as(Int.self) {
                    AxisValueLabel { Text("\(percent)%").font(.caption2) }
                }
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            if self.interactiveHover {
                GeometryReader { geometry in
                    Color.clear.contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case let .active(point) = phase,
                                  let anchor = proxy.plotFrame,
                                  geometry[anchor].contains(point),
                                  let date: Date = proxy.value(atX: point.x - geometry[anchor].minX)
                            else {
                                self.hovered = nil
                                return
                            }
                            self.hovered = self.model.samples.min {
                                abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                            }
                        }
                }
            }
        }
    }

    private func line(
        _ samples: [QuotaBurndownModel.Sample],
        name: String,
        color: Color,
        stroke: StrokeStyle) -> some ChartContent
    {
        ForEach(samples, id: \.date) { sample in
            LineMark(
                x: .value("Time", sample.date),
                y: .value(L("Usage remaining"), sample.remainingPercent),
                series: .value("Series", name))
                .interpolationMethod(.linear)
                .lineStyle(stroke)
                .foregroundStyle(color)
        }
    }

    private var footer: some View {
        HStack {
            if let hovered = self.hovered {
                let idealAtHover = self.model.idealRemainingPercent(at: hovered.date)
                let delta = Int((hovered.remainingPercent - idealAtHover).rounded())
                let deltaText = delta == 0 ? "0%" : (delta > 0 ? "+\(delta)%" : "\(delta)%")
                Text(self.timestamp(hovered.date))
                Spacer()
                HStack(spacing: 6) {
                    Text(L("%d%% left", Int(hovered.remainingPercent.rounded())))
                        .foregroundStyle(self.color)
                    Text("(\(deltaText))")
                        .foregroundStyle(delta >= 0 ? Color.green : Color.orange)
                }
            } else {
                Text(self.timestamp(self.model.start))
                Spacer()
                Text(self.timestamp(self.model.reset))
            }
        }
        .lineLimit(1)
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(height: 16)
    }

    private func timestamp(_ date: Date) -> String {
        let format = Date.FormatStyle.dateTime.hour().minute().locale(codexBarLocalizedLocale())
        if !Calendar.current.isDate(self.model.start, inSameDayAs: self.model.reset) {
            return date.formatted(format.month(.abbreviated).day())
        }
        return date.formatted(format)
    }
}
