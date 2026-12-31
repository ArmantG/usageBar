import CodexBarCore
import Foundation

struct QuotaBurndownModel: Equatable, Sendable {
    private static let resetEquivalenceTolerance: TimeInterval = 2 * 60

    struct Sample: Equatable, Sendable {
        let date: Date
        let remainingPercent: Double
    }

    enum ForecastStatus: Equatable, Sendable {
        case exhausted
        case ahead(reservePercent: Double)
        case onTrack
        case burningFast(deficitPercent: Double, projectedRunOutAt: Date?)
    }

    let start: Date
    let reset: Date
    let samples: [Sample]
    let ideal: [Sample]
    let projected: [Sample]
    let projectedRunOutAt: Date?
    let projectedRemainingAtReset: Double?
    let currentRemainingPercent: Double?
    let expectedRemainingAtCurrent: Double?
    let paceDeltaPercent: Double?
    let willLastToReset: Bool
    let forecastStatus: ForecastStatus

    init?(
        history: PlanUtilizationSeriesHistory,
        window: RateWindow,
        now: Date,
        usageDecreaseTolerance: Double = 0)
    {
        self.init(
            window: window,
            now: now,
            samples: history.entries,
            usageDecreaseTolerance: usageDecreaseTolerance)
    }

    init?(
        window: RateWindow,
        now: Date,
        samples: [PlanUtilizationHistoryEntry] = [],
        usageDecreaseTolerance: Double = 0)
    {
        guard window.usedPercent.isFinite,
              !window.isSyntheticPlaceholder,
              let windowMinutes = window.windowMinutes,
              windowMinutes > 0,
              let reset = window.resetsAt,
              reset.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite
        else { return nil }

        let duration = Double(windowMinutes) * 60
        guard duration.isFinite, duration > 0 else { return nil }

        let start = reset.addingTimeInterval(-duration)
        guard start.timeIntervalSinceReferenceDate.isFinite,
              start < reset,
              start <= now,
              now < reset
        else { return nil }

        let historicalSamples = samples.filter { entry in
            guard entry.capturedAt >= start,
                  entry.capturedAt <= now,
                  entry.capturedAt.timeIntervalSinceReferenceDate.isFinite,
                  entry.usedPercent.isFinite,
                  entry.resetsAt.map({
                      abs($0.timeIntervalSince(reset)) <= Self.resetEquivalenceTolerance
                  }) ?? true
            else { return false }
            return true
        }

        var currentSegment: [PlanUtilizationHistoryEntry] = []
        for sample in historicalSamples + [.init(capturedAt: now, usedPercent: window.usedPercent, resetsAt: reset)] {
            if let last = currentSegment.last {
                if sample.capturedAt == last.capturedAt {
                    currentSegment[currentSegment.count - 1] = sample
                    continue
                }
                let tolerance = sample.resetsAt != nil && sample.resetsAt == last.resetsAt
                    ? usageDecreaseTolerance : 0
                if last.usedPercent - sample.usedPercent > tolerance {
                    currentSegment.removeAll(keepingCapacity: true)
                }
            }
            currentSegment.append(sample)
        }

        self.start = start
        self.reset = reset
        self.samples = currentSegment.map { sample in
            Sample(
                date: sample.capturedAt,
                remainingPercent: (100 - sample.usedPercent).clamped(to: 0...100))
        }
        self.ideal = [
            Sample(date: start, remainingPercent: 100),
            Sample(date: reset, remainingPercent: 0),
        ]

        guard let current = self.samples.last else { return nil }
        let remaining = current.remainingPercent
        let expected = Self.idealRemainingPercent(at: current.date, start: start, reset: reset)
        let delta = remaining - expected
        self.currentRemainingPercent = remaining
        self.expectedRemainingAtCurrent = expected
        self.paceDeltaPercent = delta

        if remaining <= 0 {
            self.projected = []
            self.projectedRunOutAt = nil
            self.projectedRemainingAtReset = 0
            self.willLastToReset = false
            self.forecastStatus = .exhausted
            return
        }

        if let rate = Self.burnRate(first: self.samples.first, current: current, start: start) {
            let remainingTime = reset.timeIntervalSince(current.date)
            let secondsToZero = rate > 0 ? remaining / rate : .infinity
            if secondsToZero.isFinite, secondsToZero < remainingTime,
               current.date.addingTimeInterval(secondsToZero) < reset
            {
                let runOut = current.date.addingTimeInterval(secondsToZero)
                self.projected = [current, Sample(date: runOut, remainingPercent: 0)]
                self.projectedRunOutAt = runOut
                self.projectedRemainingAtReset = 0
                self.willLastToReset = false
            } else {
                let atReset = max(0, remaining - rate * remainingTime)
                self.projected = [current, Sample(date: reset, remainingPercent: atReset)]
                self.projectedRunOutAt = nil
                self.projectedRemainingAtReset = atReset
                self.willLastToReset = true
            }
        } else {
            // Avoid extrapolating the first few minutes of a fresh window.
            self.projected = []
            self.projectedRunOutAt = nil
            self.projectedRemainingAtReset = nil
            self.willLastToReset = false
        }

        if abs(delta) <= 2 {
            self.forecastStatus = .onTrack
        } else if delta > 2 {
            self.forecastStatus = .ahead(reservePercent: delta)
        } else {
            self.forecastStatus = .burningFast(deficitPercent: -delta, projectedRunOutAt: self.projectedRunOutAt)
        }
    }

    func idealRemainingPercent(at date: Date) -> Double {
        Self.idealRemainingPercent(at: date, start: self.start, reset: self.reset)
    }

    private static func idealRemainingPercent(at date: Date, start: Date, reset: Date) -> Double {
        let fraction = reset.timeIntervalSince(date) / reset.timeIntervalSince(start)
        return fraction.isFinite ? fraction.clamped(to: 0...1) * 100 : (date < start ? 100 : 0)
    }

    private static func burnRate(first: Sample?, current: Sample, start: Date) -> Double? {
        if let first {
            let span = current.date.timeIntervalSince(first.date)
            let burned = first.remainingPercent - current.remainingPercent
            if span.isFinite, span >= 15 * 60, burned > 0.1 {
                return burned / span
            }
        }

        let elapsed = current.date.timeIntervalSince(start)
        guard elapsed.isFinite, elapsed >= 5 * 60 else { return nil }
        return (100 - current.remainingPercent) / elapsed
    }
}
