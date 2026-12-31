import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

@MainActor
struct FloatingMonitorModelTests {
    @Test
    func `exhausted lane renders compact cross countdown`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lane = FloatingMonitorLane(
            id: "codex-session",
            title: "Session",
            usedPercent: 100,
            remainingPercent: 0,
            resetsAt: now.addingTimeInterval(45 * 60),
            resetDescription: nil,
            paceDeltaPercent: nil,
            paceSummary: nil,
            runOutSummary: nil,
            isExhausted: true,
            isPrimarySession: true)

        #expect(lane.countdownText(now: now) == "× 45m")
        #expect(lane.displayPercent(showUsed: false) == 0)
        #expect(lane.displayPercent(showUsed: true) == 100)
    }

    @Test
    func `healthy lane renders compact countdown without cross`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lane = FloatingMonitorLane(
            id: "codex-session",
            title: "Session",
            usedPercent: 25,
            remainingPercent: 75,
            resetsAt: now.addingTimeInterval(2 * 3600 + 15 * 60),
            resetDescription: nil,
            paceDeltaPercent: -10,
            paceSummary: "+10% reserve",
            runOutSummary: "Lasts to reset",
            isExhausted: false,
            isPrimarySession: true)

        #expect(lane.countdownText(now: now) == "2h 15m")
        #expect(lane.displayPercent(showUsed: false) == 75)
        #expect(lane.displayPercent(showUsed: true) == 25)
    }

    @Test
    func `compact account label strips email domain and truncates cleanly`() {
        #expect(FloatingMonitorAccountItem.compactAccountLabel("armantgold@gmail.com") == "armantgold")
        #expect(FloatingMonitorAccountItem.compactAccountLabel("zanmarevantonder@gmail.com") == "zanmarevant…")
        #expect(FloatingMonitorAccountItem.compactAccountLabel("Main") == "Main")
    }

    @Test
    func `burndown model resolves from live weekly window even when history is empty`() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let weekly = RateWindow(
            usedPercent: 52,
            windowMinutes: 10080,
            resetsAt: now.addingTimeInterval(3 * 86400),
            resetDescription: nil)

        let model = try #require(FloatingMonitorModel.resolveBurndownModel(
            provider: .codex,
            histories: [],
            weeklyWindow: weekly,
            sessionWindow: nil,
            now: now))

        #expect(model.samples.last?.remainingPercent == 48)
        #expect(model.reset == weekly.resetsAt)
    }

    @Test
    func `menu descriptor includes floating monitor and usage analytics actions`() {
        let section = MenuDescriptor.metaSection(updateReady: false)
        let hasMonitor = section.entries.contains {
            if case .action(_, .openFloatingMonitor) = $0 { return true }
            return false
        }
        let hasAnalytics = section.entries.contains {
            if case .action(_, .openUsageAnalytics) = $0 { return true }
            return false
        }
        #expect(hasMonitor)
        #expect(hasAnalytics)
    }

    @Test
    func `account readiness requires non-empty non-stale non-exhausted lanes`() {
        let healthyLane = FloatingMonitorLane(
            id: "s",
            title: "Session",
            usedPercent: 20,
            remainingPercent: 80,
            resetsAt: nil,
            resetDescription: nil,
            paceDeltaPercent: nil,
            paceSummary: nil,
            runOutSummary: nil,
            isExhausted: false,
            isPrimarySession: true)
        let empty = FloatingMonitorAccountItem(
            id: "empty",
            provider: .codex,
            providerName: "Codex",
            accountLabel: nil,
            planText: nil,
            accentHex: "#000000",
            sessionLane: nil,
            weeklyLane: nil,
            extraLanes: [],
            burndownModel: nil,
            lastUpdatedAt: nil,
            errorMessage: nil,
            isStale: false)
        let stale = FloatingMonitorAccountItem(
            id: "stale",
            provider: .codex,
            providerName: "Codex",
            accountLabel: nil,
            planText: nil,
            accentHex: "#000000",
            sessionLane: healthyLane,
            weeklyLane: nil,
            extraLanes: [],
            burndownModel: nil,
            lastUpdatedAt: nil,
            errorMessage: nil,
            isStale: true)
        let ready = FloatingMonitorAccountItem(
            id: "ready",
            provider: .codex,
            providerName: "Codex",
            accountLabel: nil,
            planText: nil,
            accentHex: "#000000",
            sessionLane: healthyLane,
            weeklyLane: nil,
            extraLanes: [],
            burndownModel: nil,
            lastUpdatedAt: nil,
            errorMessage: nil,
            isStale: false)

        #expect(empty.isReady == false)
        #expect(stale.isReady == false)
        #expect(ready.isReady == true)
    }

    @Test
    func `dock policy promotes analytics window and excludes floating monitor`() {
        let analytics = DockIconWindowDescriptor(
            identifier: UsageAnalyticsWindowIdentity.identifier,
            frameAutosaveName: UsageAnalyticsWindowIdentity.frameAutosaveName,
            title: "UsageBar Analytics",
            classNames: ["NSWindow"],
            width: 1080,
            height: 720,
            isVisible: true,
            isMiniaturized: false,
            canBecomeKey: true,
            isKnownSettingsWindow: false)
        let analyticsMini = DockIconWindowDescriptor(
            identifier: UsageAnalyticsWindowIdentity.identifier,
            frameAutosaveName: UsageAnalyticsWindowIdentity.frameAutosaveName,
            title: "UsageBar Analytics",
            classNames: ["NSWindow"],
            width: 1080,
            height: 720,
            isVisible: false,
            isMiniaturized: true,
            canBecomeKey: true,
            isKnownSettingsWindow: false)
        let monitor = DockIconWindowDescriptor(
            identifier: FloatingMonitorWindowIdentity.identifier,
            frameAutosaveName: FloatingMonitorWindowIdentity.frameAutosaveName,
            title: "UsageBar Monitor",
            classNames: ["NSPanel"],
            width: 380,
            height: 420,
            isVisible: true,
            isMiniaturized: false,
            canBecomeKey: true,
            isKnownSettingsWindow: false)

        #expect(DockIconPolicyDecision.shouldPromoteForPresentedWindow(analytics) == true)
        #expect(DockIconPolicyDecision.shouldUseRegularActivationPolicy(windows: [analyticsMini]) == true)
        #expect(monitor.isRealWindow == false)
        #expect(DockIconPolicyDecision.shouldUseRegularActivationPolicy(windows: [monitor]) == false)
    }
}
