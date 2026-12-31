import CodexBarCore
import Foundation
import SwiftUI
import Testing
@testable import CodexBar

struct QuotaBurndownModelTests {
    @Test
    func `builds current window samples and ideal line`() throws {
        let reset = Self.now.addingTimeInterval(2 * 3600)
        let history = Self.history(entries: [
            Self.entry(hoursBeforeNow: 2, usedPercent: 20, reset: reset),
            Self.entry(hoursBeforeNow: 1, usedPercent: 45, reset: reset),
        ])

        let model = try #require(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: 60, reset: reset),
            now: Self.now))

        #expect(model.start == reset.addingTimeInterval(-5 * 3600))
        #expect(model.reset == reset)
        #expect(model.samples == [
            .init(date: Self.now.addingTimeInterval(-2 * 3600), remainingPercent: 80),
            .init(date: Self.now.addingTimeInterval(-3600), remainingPercent: 55),
            .init(date: Self.now, remainingPercent: 40),
        ])
        #expect(model.ideal == [
            .init(date: reset.addingTimeInterval(-5 * 3600), remainingPercent: 100),
            .init(date: reset, remainingPercent: 0),
        ])
    }

    @Test
    func `isolates the current reset and keeps only the newest segment after a usage drop`() throws {
        let reset = Self.now.addingTimeInterval(2 * 3600)
        let priorReset = reset.addingTimeInterval(-5 * 3600)
        let history = Self.history(entries: [
            Self.entry(hoursBeforeNow: 6, usedPercent: 90, reset: priorReset),
            Self.entry(hoursBeforeNow: 4, usedPercent: 70, reset: reset),
            Self.entry(hoursBeforeNow: 2, usedPercent: 80, reset: reset),
            Self.entry(hoursBeforeNow: 1.5, usedPercent: 85, reset: priorReset),
            Self.entry(hoursBeforeNow: 1, usedPercent: 10, reset: reset),
            Self.entry(hoursBeforeNow: 0.5, usedPercent: 25, reset: reset),
        ])

        let model = try #require(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: 30, reset: reset),
            now: Self.now))

        #expect(model.samples == [
            .init(date: Self.now.addingTimeInterval(-3600), remainingPercent: 90),
            .init(date: Self.now.addingTimeInterval(-1800), remainingPercent: 75),
            .init(date: Self.now, remainingPercent: 70),
        ])
    }

    @Test
    func `accepts small reset timestamp drift while excluding another cycle`() throws {
        let reset = Self.now.addingTimeInterval(2 * 3600)
        let history = Self.history(entries: [
            Self.entry(hoursBeforeNow: 2, usedPercent: 20, reset: reset.addingTimeInterval(90)),
            Self.entry(hoursBeforeNow: 1, usedPercent: 40, reset: reset.addingTimeInterval(-5 * 3600)),
        ])

        let model = try #require(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: 50, reset: reset),
            now: Self.now))

        #expect(model.samples == [
            .init(date: Self.now.addingTimeInterval(-2 * 3600), remainingPercent: 80),
            .init(date: Self.now, remainingPercent: 50),
        ])
    }

    @Test
    func `requires a valid current reset and duration`() {
        let history = Self.history(entries: [])

        #expect(QuotaBurndownModel(
            history: history,
            window: RateWindow(
                usedPercent: 10,
                windowMinutes: 300,
                resetsAt: nil,
                resetDescription: nil),
            now: Self.now) == nil)
        #expect(QuotaBurndownModel(
            history: history,
            window: RateWindow(
                usedPercent: 10,
                windowMinutes: 0,
                resetsAt: Self.now.addingTimeInterval(3600),
                resetDescription: nil),
            now: Self.now) == nil)
        #expect(QuotaBurndownModel(
            history: history,
            window: RateWindow(
                usedPercent: 10,
                windowMinutes: 300,
                resetsAt: Self.now.addingTimeInterval(3600),
                resetDescription: nil,
                isSyntheticPlaceholder: true),
            now: Self.now) == nil)
    }

    @Test
    func `uses the live window when history has no current samples`() throws {
        let reset = Self.now.addingTimeInterval(2 * 3600)
        let history = Self.history(entries: [
            Self.entry(hoursBeforeNow: 6, usedPercent: 80, reset: reset.addingTimeInterval(-5 * 3600)),
        ])

        let model = try #require(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: 125, reset: reset),
            now: Self.now))

        #expect(model.samples == [.init(date: Self.now, remainingPercent: 0)])
    }

    @Test
    func `deduplicates timestamps skips nonfinite history and rejects nonfinite live usage`() throws {
        let reset = Self.now.addingTimeInterval(2 * 3600)
        let duplicateDate = Self.now.addingTimeInterval(-3600)
        let history = Self.history(entries: [
            .init(capturedAt: Self.now.addingTimeInterval(-2 * 3600), usedPercent: .nan, resetsAt: reset),
            .init(capturedAt: duplicateDate, usedPercent: 20, resetsAt: reset),
            .init(capturedAt: duplicateDate, usedPercent: 30, resetsAt: reset),
            .init(capturedAt: Self.now, usedPercent: 40, resetsAt: reset),
        ])

        let model = try #require(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: 150, reset: reset),
            now: Self.now))

        #expect(model.samples == [
            .init(date: duplicateDate, remainingPercent: 70),
            .init(date: Self.now, remainingPercent: 0),
        ])
        #expect(QuotaBurndownModel(
            history: history,
            window: Self.window(usedPercent: .infinity, reset: reset),
            now: Self.now) == nil)
    }

    @Test
    func `cumulative pace projects a reserve and clamps the ideal outside the window`() throws {
        let reset = Self.now.addingTimeInterval(7200)
        let model = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: 30, reset: reset), now: Self.now))
        #expect(model.currentRemainingPercent == 70)
        #expect(model.expectedRemainingAtCurrent == 40)
        #expect(model.paceDeltaPercent == 30)
        #expect(model.forecastStatus == .ahead(reservePercent: 30))
        #expect(model.willLastToReset)
        #expect(model.projectedRunOutAt == nil)
        #expect(model.projectedRemainingAtReset == 50)
        #expect(model.projected == [
            .init(date: Self.now, remainingPercent: 70),
            .init(date: reset, remainingPercent: 50),
        ])
        #expect(model.idealRemainingPercent(at: model.start.addingTimeInterval(-1)) == 100)
        #expect(model.idealRemainingPercent(at: model.start.addingTimeInterval(9000)) == 50)
        #expect(model.idealRemainingPercent(at: reset.addingTimeInterval(1)) == 0)
    }

    @Test
    func `fast usage projects the exact date of depletion from the latest segment`() throws {
        let reset = Self.now.addingTimeInterval(7200)
        let samples = [
            Self.entry(hoursBeforeNow: 2, usedPercent: 90, reset: reset),
            Self.entry(hoursBeforeNow: 1, usedPercent: 40, reset: reset),
        ]
        let window = Self.window(usedPercent: 80, reset: reset)
        let model = try #require(QuotaBurndownModel(window: window, now: Self.now, samples: samples))
        let runOut = Self.now.addingTimeInterval(1800)
        #expect(model == QuotaBurndownModel(history: Self.history(entries: samples), window: window, now: Self.now))
        #expect(model.paceDeltaPercent == -20)
        #expect(model.forecastStatus == .burningFast(deficitPercent: 20, projectedRunOutAt: runOut))
        #expect(!model.willLastToReset)
        #expect(model.projectedRunOutAt == runOut)
        #expect(model.projectedRemainingAtReset == 0)
        #expect(model.projected == [
            .init(date: Self.now, remainingPercent: 20),
            .init(date: runOut, remainingPercent: 0),
        ])
    }

    @Test
    func `exhaustion wins over near reset on pace status`() throws {
        let model = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: 100, reset: Self.now.addingTimeInterval(60)), now: Self.now))
        #expect(model.forecastStatus == .exhausted)
        #expect(!model.willLastToReset)
        #expect(model.projected.isEmpty)
        #expect(model.projectedRunOutAt == nil)
        #expect(model.projectedRemainingAtReset == 0)
    }

    @Test
    func `brief or flat samples fall back to cumulative rate and reaching zero at reset is on time`() throws {
        let reset = Self.now.addingTimeInterval(7200)
        for prior in [
            Self.entry(hoursBeforeNow: 0.1, usedPercent: 20, reset: reset),
            Self.entry(hoursBeforeNow: 1, usedPercent: 60, reset: reset),
        ] {
            let model = try #require(QuotaBurndownModel(
                window: Self.window(usedPercent: 60, reset: reset), now: Self.now, samples: [prior]))
            #expect(model.forecastStatus == .onTrack)
            #expect(model.willLastToReset)
            #expect(model.projectedRunOutAt == nil)
            #expect(model.projected.last == .init(date: reset, remainingPercent: 0))
        }
    }

    @Test
    func `no projection until five minutes and zero burn stays flat`() throws {
        let fresh = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: 4, reset: Self.now.addingTimeInterval(17701)), now: Self.now))
        #expect(fresh.projected.isEmpty)
        #expect(fresh.projectedRemainingAtReset == nil)
        #expect(!fresh.willLastToReset)
        let idle = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: 0, reset: Self.now.addingTimeInterval(17700)), now: Self.now))
        #expect(idle.willLastToReset)
        #expect(idle.projectedRemainingAtReset == 100)
        #expect(idle.projected.last?.date == idle.reset)
    }

    @Test(arguments: [58.0, 62.0])
    func `two points either side of the ideal are still on pace`(used: Double) throws {
        let reset = Self.now.addingTimeInterval(7200)
        let model = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: used, reset: reset), now: Self.now))
        #expect(model.forecastStatus == .onTrack)
        #expect(model.willLastToReset == (used <= 60))
    }

    @MainActor
    @Test
    func `OpenCode Go exposes its session series and both chart layouts fit the menu`() throws {
        let reset = Self.now.addingTimeInterval(7200)
        let samples = [
            Self.entry(hoursBeforeNow: 1, usedPercent: 40, reset: reset),
            Self.entry(hoursBeforeNow: 0, usedPercent: 80, reset: reset),
        ]
        let chart = QuotaBurndownChartMenuView(
            provider: .opencodego, histories: [Self.history(entries: samples)], width: 296, referenceDate: Self.now)
        #expect(chart.hasSeries)

        let model = try #require(QuotaBurndownModel(
            window: Self.window(usedPercent: 80, reset: reset), now: Self.now, samples: samples))
        for compact in [true, false] {
            let content = GlidePathBurndownChartView(
                model: model, color: .blue, compact: compact, interactiveHover: !compact)
                .frame(width: 264)
            let image = try #require(ImageRenderer(content: content).cgImage)
            #expect(image.width == 264)
            #expect(image.height > 130)
        }
    }

    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    private static func history(entries: [PlanUtilizationHistoryEntry]) -> PlanUtilizationSeriesHistory {
        PlanUtilizationSeriesHistory(name: .session, windowMinutes: 300, entries: entries)
    }

    private static func entry(
        hoursBeforeNow: Double,
        usedPercent: Double,
        reset: Date?) -> PlanUtilizationHistoryEntry
    {
        PlanUtilizationHistoryEntry(
            capturedAt: self.now.addingTimeInterval(-hoursBeforeNow * 3600),
            usedPercent: usedPercent,
            resetsAt: reset)
    }

    private static func window(usedPercent: Double, reset: Date) -> RateWindow {
        RateWindow(
            usedPercent: usedPercent,
            windowMinutes: 300,
            resetsAt: reset,
            resetDescription: nil)
    }
}
