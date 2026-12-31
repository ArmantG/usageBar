import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct UsageAnalyticsModelTests {
    @Test
    func `filters projects by provider search query and independent chats toggle`() {
        let rows: [SpendDashboardModel.ProjectRow] = [
            .init(
                rank: 1,
                provider: .codex,
                providerName: "Codex",
                sourceID: "codex-main",
                projectName: "usageBar",
                path: "/Users/dev/usageBar",
                totalTokens: 500_000,
                totalCost: 12.50,
                isProjectless: false),
            .init(
                rank: 2,
                provider: .claude,
                providerName: "Claude",
                sourceID: "claude-main",
                projectName: "Independent chat",
                path: nil,
                totalTokens: 120_000,
                totalCost: 4.10,
                isProjectless: true),
            .init(
                rank: 3,
                provider: .codex,
                providerName: "Codex",
                sourceID: "codex-secondary",
                projectName: "foliopress",
                path: "/Users/dev/foliopress",
                totalTokens: 300_000,
                totalCost: 8.00,
                isProjectless: false),
        ]

        let defaultFiltered = UsageAnalyticsModel.filterProjects(
            rows,
            providerFilter: nil,
            searchQuery: "",
            showIndependentChats: false)
        #expect(defaultFiltered.map(\.projectName) == ["usageBar", "foliopress"])
        #expect(defaultFiltered.map(\.rank) == [1, 2])

        let withChats = UsageAnalyticsModel.filterProjects(
            rows,
            providerFilter: nil,
            searchQuery: "",
            showIndependentChats: true)
        #expect(withChats.count == 3)

        let queryFiltered = UsageAnalyticsModel.filterProjects(
            rows,
            providerFilter: .codex,
            searchQuery: "usage",
            showIndependentChats: true)
        #expect(queryFiltered.map(\.projectName) == ["usageBar"])
    }

    @Test
    func `builds token mix without double-counting overlapping cache and reasoning facets`() {
        let mix = CostUsageTokenMix(
            inputTokens: 150,
            outputTokens: 50,
            cacheReadTokens: 120,
            cacheCreationTokens: 0,
            reasoningTokens: 40)

        let slices = UsageAnalyticsModel.buildTokenMixSlices(from: mix)
        #expect(slices.map(\.kind) == [.input, .output, .cacheRead, .reasoning])
        let ioShares = slices.compactMap(\.primaryIOShare)
        #expect(ioShares.count == 2)
        #expect(abs(ioShares.reduce(0, +) - 1.0) < 0.0001)
        #expect(slices.first(where: { $0.kind == .input })?.primaryIOShare == 0.75)
        #expect(slices.first(where: { $0.kind == .cacheRead })?.primaryIOShare == nil)
        #expect(slices.first(where: { $0.kind == .reasoning })?.primaryIOShare == nil)
    }

    @Test
    func `merges live and historical sessions without duplication and detects subagents strictly`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let liveShared = AgentSession(
            id: "main-session-1",
            provider: .codex,
            dialect: nil,
            source: .cli,
            state: .active,
            pid: 4242,
            cwd: "/Users/dev/usageBar",
            projectName: "usageBar",
            sessionName: "Main feature build",
            startedAt: now.addingTimeInterval(-300),
            lastActivityAt: now.addingTimeInterval(-10),
            transcriptPath: nil,
            host: "local")
        let liveSubagent = AgentSession(
            id: "thread_spawn_subagent_1",
            provider: .codex,
            dialect: nil,
            source: .cli,
            state: .idle,
            pid: 4243,
            cwd: "/Users/dev/usageBar",
            projectName: "usageBar",
            sessionName: "Subagent audit",
            startedAt: now.addingTimeInterval(-200),
            lastActivityAt: now.addingTimeInterval(-20),
            transcriptPath: nil,
            host: "local")
        let historical = SpendDashboardModel.SessionRow(
            id: "hist-1",
            rank: 1,
            sessionID: "main-session-1",
            sourceID: "codex-main",
            provider: .codex,
            title: "Main feature build",
            projectName: "usageBar",
            projectPath: "/Users/dev/usageBar",
            lastActivity: now.addingTimeInterval(-3600),
            totalTokens: 250_000,
            totalCost: 5.20,
            modelName: "gpt-6.3-astra",
            sourceName: "Codex")

        let all = UsageAnalyticsModel.buildMergedSessions(
            historicalSessions: [historical],
            liveLocalSessions: [liveShared, liveSubagent],
            liveRemoteHosts: [],
            providerFilter: nil,
            searchQuery: "",
            subagentsOnly: false,
            hidePersonalInfo: false,
            now: now)
        #expect(all.count == 2)
        #expect(all[0].sessionID == "main-session-1")
        #expect(all[0].isActiveLive == true)
        #expect(all[0].totalCost == 5.20)
        #expect(all[0].totalTokens == 250_000)
        #expect(all[0].isSubagent == false)
        #expect(all[1].sessionID == "thread_spawn_subagent_1")
        #expect(all[1].isSubagent == true)

        // Loose words like "child" or "agent-" must not false-positive as subagents.
        #expect(UsageAnalyticsModel.isLikelySubagent(
            title: "Fix child view layout",
            sessionID: "sess-1",
            sourceTag: "agent-cli") == false)
    }

    @Test
    func `restacks filtered daily points from zero baseline`() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let points: [SpendDashboardModel.DailyPoint] = [
            .init(
                sourceID: "claude",
                provider: .claude,
                providerName: "Claude",
                day: day,
                cost: 4.0,
                stackStart: 0,
                stackEnd: 4.0),
            .init(
                sourceID: "codex",
                provider: .codex,
                providerName: "Codex",
                day: day,
                cost: 6.0,
                stackStart: 4.0,
                stackEnd: 10.0),
        ]

        let filtered = UsageAnalyticsModel.restackedDailyPoints(points, providerFilter: .codex)
        #expect(filtered.count == 1)
        #expect(filtered[0].stackStart == 0)
        #expect(filtered[0].stackEnd == 6.0)
    }

    @Test
    func `scrub readout matches day summary and honors provider filter`() throws {
        let cal = Calendar(identifier: .gregorian)
        let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 30))!
        let summary = SpendDashboardModel.DailySummary(
            day: day,
            providers: [
                .init(
                    sourceID: "claude",
                    provider: .claude,
                    displayName: "Claude",
                    totalTokens: 100_000,
                    requestCount: 12,
                    totalCost: 3.00),
                .init(
                    sourceID: "codex",
                    provider: .codex,
                    displayName: "Codex",
                    totalTokens: 400_000,
                    requestCount: 40,
                    totalCost: 9.50),
            ],
            totalTokens: 500_000,
            requestCount: 52,
            totalCost: 12.50)
        let group = SpendDashboardModel.CurrencyGroup(
            currencyCode: "USD",
            providers: [],
            models: [],
            dailyPoints: [],
            dailySummaries: [summary],
            totalTokens: 500_000,
            totalCost: 12.50,
            coveredDayCount: 1,
            chartDomain: day...day.addingTimeInterval(86400),
            modelHistoryCompleteness: .complete)

        let readout = try #require(UsageAnalyticsModel.scrubReadout(forDay: day, in: group))
        #expect(readout.providerBreakdown.first?.name == "Codex")
        #expect(readout.providerBreakdown.count == 2)

        let filtered = try #require(UsageAnalyticsModel.scrubReadout(
            forDay: day,
            in: group,
            providerFilter: .claude))
        #expect(filtered.providerBreakdown.count == 1)
        #expect(filtered.providerBreakdown.first?.name == "Claude")
    }
}
