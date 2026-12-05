import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

private actor StubMCPBackend: UsageBarMCPBackend {
    private(set) var readCalls: [(provider: String?, account: String?)] = []
    private(set) var refreshCalls: [String?] = []
    private var readHandler: @Sendable (String?, String?) -> UsageBarMCPToolResult
    private var refreshHandler: @Sendable (String?) -> UsageBarMCPToolResult

    init(
        readHandler: @escaping @Sendable (String?, String?) -> UsageBarMCPToolResult = { provider, _ in
            UsageBarMCPToolResult.success(UsageBarMCPUsageResponse(
                generatedAt: "2026-12-05T21:00:00Z",
                snapshotAgeSeconds: 5,
                enabledProviders: ["codex", "antigravity"],
                accounts: [
                    UsageBarMCPAccountItem(
                        id: "codex/visible:main",
                        provider: "codex",
                        label: "Main",
                        measuredAt: "2026-12-05T20:59:55Z",
                        ageSeconds: 5,
                        stale: false,
                        refreshFailed: false,
                        lanes: [
                            UsageBarMCPLaneItem(
                                id: "session",
                                title: "Session",
                                percentLeft: 80,
                                unavailable: false,
                                resetsAt: "2026-12-06T01:00:00Z",
                                resetsInSeconds: 14400),
                        ]),
                ].filter { provider == nil || $0.provider == provider },
                providerEntries: []))
        },
        refreshHandler: @escaping @Sendable (String?) -> UsageBarMCPToolResult = { provider in
            UsageBarMCPToolResult.success(UsageBarMCPRefreshResponse(
                provider: provider ?? "all",
                refreshed: true,
                throttled: false,
                retryAfterSeconds: nil,
                usage: UsageBarMCPUsageResponse(
                    generatedAt: "2026-12-05T21:00:05Z",
                    snapshotAgeSeconds: 0,
                    enabledProviders: ["codex", "antigravity"],
                    accounts: [],
                    providerEntries: [])))
        })
    {
        self.readHandler = readHandler
        self.refreshHandler = refreshHandler
    }

    func readUsage(provider: String?, account: String?) async -> UsageBarMCPToolResult {
        self.readCalls.append((provider, account))
        return self.readHandler(provider, account)
    }

    func refreshUsage(provider: String?) async -> UsageBarMCPToolResult {
        self.refreshCalls.append(provider)
        return self.refreshHandler(provider)
    }
}

private actor RefreshRecorder {
    private(set) var providers: [UsageProvider] = []

    func record(_ provider: UsageProvider) {
        self.providers.append(provider)
    }
}

private final class MutableClock: @unchecked Sendable {
    var current: Date

    init(_ initial: Date) {
        self.current = initial
    }
}

@Suite(.serialized)
struct UsageBarMCPServerTests {
    private static func makeSampleSnapshot(now: Date) -> WidgetSnapshot {
        let twoMinutesAgo = now.addingTimeInterval(-120)
        let fiveHoursOut = now.addingTimeInterval(5 * 3600)
        let twoDaysOut = now.addingTimeInterval(2 * 86400)
        return WidgetSnapshot(
            entries: [
                WidgetSnapshot.ProviderEntry(
                    provider: .codex,
                    updatedAt: twoMinutesAgo,
                    primary: RateWindow(
                        usedPercent: 20,
                        windowMinutes: 300,
                        resetsAt: fiveHoursOut,
                        resetDescription: nil),
                    secondary: nil),
            ],
            accounts: [
                WidgetSnapshot.AccountEntry(
                    id: "codex/visible:main",
                    provider: .codex,
                    label: "Main",
                    usage: WidgetSnapshot.ProviderEntry(
                        provider: .codex,
                        updatedAt: twoMinutesAgo,
                        primary: nil,
                        secondary: nil,
                        usageRows: [
                            .init(
                                id: "session",
                                title: "Session",
                                percentLeft: 80,
                                window: RateWindow(
                                    usedPercent: 20,
                                    windowMinutes: 300,
                                    resetsAt: fiveHoursOut,
                                    resetDescription: nil)),
                            .init(
                                id: "weekly",
                                title: "Weekly",
                                percentLeft: 65,
                                window: RateWindow(
                                    usedPercent: 35,
                                    windowMinutes: 10080,
                                    resetsAt: twoDaysOut,
                                    resetDescription: nil)),
                        ])),
                WidgetSnapshot.AccountEntry(
                    id: "codex/visible:secondary",
                    provider: .codex,
                    label: "Secondary",
                    usage: WidgetSnapshot.ProviderEntry(
                        provider: .codex,
                        updatedAt: twoMinutesAgo,
                        primary: nil,
                        secondary: nil,
                        usageRows: [
                            .init(id: "session", title: "Session", percentLeft: 100, window: nil),
                        ])),
                WidgetSnapshot.AccountEntry(
                    id: "antigravity/token:main",
                    provider: .antigravity,
                    label: "Main",
                    usage: WidgetSnapshot.ProviderEntry(
                        provider: .antigravity,
                        updatedAt: twoMinutesAgo,
                        primary: nil,
                        secondary: nil,
                        usageRows: [
                            .init(id: "antigravity-quota-summary-gemini-5h", title: "Gemini 5-hour", percentLeft: nil),
                            .init(
                                id: "antigravity-quota-summary-gemini-weekly",
                                title: "Gemini weekly",
                                percentLeft: 0),
                        ])),
                WidgetSnapshot.AccountEntry(
                    id: "antigravity/token:secondary",
                    provider: .antigravity,
                    label: "user@example.com",
                    usage: WidgetSnapshot.ProviderEntry(
                        provider: .antigravity,
                        updatedAt: twoMinutesAgo,
                        primary: nil,
                        secondary: nil,
                        usageRows: [
                            .init(id: "antigravity-quota-summary-gemini-5h", title: "Gemini 5-hour", percentLeft: 95),
                        ]),
                    refreshFailed: true),
            ],
            enabledProviders: [.codex, .antigravity],
            generatedAt: now)
    }

    @Test
    func `HTTP parser rejects external hosts, cross-origin browsers, and unauthorized requests`() async {
        let backend = StubMCPBackend()
        let dispatcher = UsageBarMCPDispatcher(serverVersion: "0.85.0", authToken: "secret-token", backend: backend)

        let badHost = UsageBarMCPHTTPRequest(
            method: "GET",
            path: "/health",
            headers: ["host": "evil.example:48123", "authorization": "Bearer secret-token"],
            body: Data())
        #expect(await dispatcher.handleHTTPRequest(badHost).statusCode == 403)

        let badOrigin = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: [
                "host": "127.0.0.1:48123",
                "origin": "https://evil.example",
                "authorization": "Bearer secret-token",
            ],
            body: Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}".utf8))
        #expect(await dispatcher.handleHTTPRequest(badOrigin).statusCode == 403)

        let missingAuth = UsageBarMCPHTTPRequest(
            method: "GET",
            path: "/health",
            headers: ["host": "localhost:48123"],
            body: Data())
        #expect(await dispatcher.handleHTTPRequest(missingAuth).statusCode == 401)

        let loopbackOriginHealth = UsageBarMCPHTTPRequest(
            method: "GET",
            path: "/health",
            headers: [
                "host": "127.0.0.1:48123",
                "origin": "http://127.0.0.1:3000",
                "authorization": "Bearer secret-token",
            ],
            body: Data())
        #expect(await dispatcher.handleHTTPRequest(loopbackOriginHealth).statusCode == 200)

        let getMCP = UsageBarMCPHTTPRequest(
            method: "GET",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123", "authorization": "Bearer secret-token"],
            body: Data())
        let getMCPResponse = await dispatcher.handleHTTPRequest(getMCP)
        #expect(getMCPResponse.statusCode == 405)
        #expect(getMCPResponse.headerValue(named: "Allow") == "POST, DELETE")
    }

    @Test
    func `HTTP parser supports incremental chunk delivery and rejects oversized payloads`() {
        let payload = Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}".utf8)
        let raw = Data((
            "POST /mcp HTTP/1.1\r\n"
                + "Host: 127.0.0.1:48123\r\n"
                + "Content-Length: \(payload.count)\r\n"
                + "\r\n").utf8) + payload

        let splitIndex = raw.count - 5
        #expect(UsageBarMCPHTTPParser.parse(Data(raw[..<splitIndex])) == .incomplete)
        guard case let .complete(parsed) = UsageBarMCPHTTPParser.parse(raw) else {
            Issue.record("Expected complete HTTP request")
            return
        }
        #expect(parsed.method == "POST")
        #expect(parsed.path == "/mcp")
        #expect(parsed.body == payload)

        let oversized = Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 999999\r\n\r\n".utf8)
        guard case let .error(errorResponse) = UsageBarMCPHTTPParser.parse(oversized) else {
            Issue.record("Expected 413 payload error")
            return
        }
        #expect(errorResponse.statusCode == 413)
    }

    @Test
    func `dispatcher handles MCP lifecycle, tools list, and tool calls`() async throws {
        let backend = StubMCPBackend()
        let dispatcher = UsageBarMCPDispatcher(
            serverVersion: "0.85.0",
            backend: backend,
            sessionID: "fixture-session")

        let initReq = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123"],
            body: Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#
                .utf8))
        let initResp = await dispatcher.handleHTTPRequest(initReq)
        #expect(initResp.statusCode == 200)
        #expect(initResp.headerValue(named: "Mcp-Session-Id") == "fixture-session")
        let initJSON = try JSONDecoder().decode(UsageBarMCPJSONValue.self, from: initResp.body)
        #expect(initJSON.objectValue?["result"]?.objectValue?["protocolVersion"]?.stringValue == "2025-06-18")

        let notifyReq = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123"],
            body: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        let notifyResp = await dispatcher.handleHTTPRequest(notifyReq)
        #expect(notifyResp.statusCode == 202)
        #expect(notifyResp.body.isEmpty)

        let listReq = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123"],
            body: Data(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#.utf8))
        let listResp = await dispatcher.handleHTTPRequest(listReq)
        let listJSON = try JSONDecoder().decode(UsageBarMCPJSONValue.self, from: listResp.body)
        let tools = listJSON.objectValue?["result"]?.objectValue?["tools"]
        guard case let .array(toolArray) = tools else {
            Issue.record("Expected tools array")
            return
        }
        let toolNames = toolArray.compactMap { $0.objectValue?["name"]?.stringValue }
        #expect(toolNames == ["read_usage", "refresh_usage"])

        let callReadReq = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123"],
            body: Data(
                (#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":"#
                    + #"{"name":"read_usage","arguments":{"provider":"codex","account":"Main"}}}"#)
                    .utf8))
        let callReadResp = await dispatcher.handleHTTPRequest(callReadReq)
        #expect(callReadResp.statusCode == 200)
        let readCalls = await backend.readCalls
        #expect(readCalls.count == 1)
        #expect(readCalls.first?.provider == "codex")
        #expect(readCalls.first?.account == "Main")

        let badMethodReq = UsageBarMCPHTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["host": "127.0.0.1:48123"],
            body: Data(#"{"jsonrpc":"2.0","id":4,"method":"resources/list"}"#.utf8))
        let badMethodResp = await dispatcher.handleHTTPRequest(badMethodReq)
        let badMethodJSON = try JSONDecoder().decode(UsageBarMCPJSONValue.self, from: badMethodResp.body)
        #expect(badMethodJSON.objectValue?["error"]?.objectValue?["code"] == .integer(-32601))
    }

    @Test
    func `usage response keeps all four accounts, unavailable nil lanes, and safe private labels`() throws {
        let now = Date(timeIntervalSince1970: 1_796_505_600)
        let snapshot = Self.makeSampleSnapshot(now: now)
        let all = UsageBarMCPService.buildUsageResponse(
            from: snapshot,
            enabledProviders: ["codex", "antigravity"],
            hidePersonalInfo: true,
            now: now)

        #expect(all.accounts.count == 4)
        #expect(all.providerEntries.isEmpty)
        #expect(all.accounts.map(\.label) == ["Main", "Secondary", "Main", "Account 2"])
        #expect(all.accounts.allSatisfy { !$0.label.contains("@") })

        let agMain = try #require(all.accounts.first { $0.provider == "antigravity" && $0.label == "Main" })
        #expect(agMain.ageSeconds == 120)
        #expect(agMain.stale == false)
        #expect(agMain.lanes.first?.unavailable == true)
        #expect(agMain.lanes.first?.percentLeft == nil)
        #expect(agMain.lanes.last?.unavailable == false)
        #expect(agMain.lanes.last?.percentLeft == 0)

        let agFailed = try #require(all.accounts.first { $0.provider == "antigravity" && $0.refreshFailed })
        #expect(agFailed.stale == true)

        let encoded = UsageBarMCPToolResult.success(all).text
        #expect(encoded.contains("\"percentLeft\":null"))
        #expect(!encoded.contains("user@example.com"))

        let filtered = UsageBarMCPService.buildUsageResponse(
            from: snapshot,
            enabledProviders: ["codex", "antigravity"],
            hidePersonalInfo: true,
            providerFilter: "codex",
            accountFilter: "Main",
            now: now)
        #expect(filtered.accounts.count == 1)
        #expect(filtered.accounts.first?.provider == "codex")
        #expect(filtered.accounts.first?.label == "Main")
    }

    @Test
    @MainActor
    func `service enforces per-provider refresh cooldown and independent provider refreshes`() async {
        let defaults = InMemoryUserDefaults()
        let config = testConfigStore(suiteName: "UsageBarMCPServerTests-cooldown")
        let settings = ProviderUsageItemVisibilityTests.settings(defaults: defaults, configStore: config)
        let store = UsageStore(
            fetcher: UsageFetcher(),
            browserDetection: BrowserDetection(cacheTTL: 0),
            settings: settings,
            startupBehavior: .testing)
        settings.setProviderEnabled(provider: .codex, metadata: store.metadata(for: .codex), enabled: true)
        settings.setProviderEnabled(
            provider: .antigravity,
            metadata: store.metadata(for: .antigravity),
            enabled: true)

        let recorder = RefreshRecorder()
        let clock = MutableClock(Date(timeIntervalSince1970: 1_796_505_600))
        store.lastQueuedWidgetSnapshot = Self.makeSampleSnapshot(now: clock.current)
        store._test_widgetSnapshotSaveOverride = { _ in }
        store._test_providerRefreshOverride = { provider in
            await recorder.record(provider)
        }
        defer {
            store._test_widgetSnapshotSaveOverride = nil
            store._test_providerRefreshOverride = nil
        }

        let service = UsageBarMCPService(
            store: store,
            cooldownSeconds: 15,
            now: { clock.current },
            fallbackSnapshotLoader: { nil })

        let firstCodex = await service.refreshUsage(provider: "codex")
        #expect(!firstCodex.isError)
        #expect(firstCodex.structuredContent?.objectValue?["refreshed"] == .bool(true))
        #expect(firstCodex.structuredContent?.objectValue?["throttled"] == .bool(false))

        clock.current = clock.current.addingTimeInterval(5)
        let throttledCodex = await service.refreshUsage(provider: "codex")
        #expect(!throttledCodex.isError)
        #expect(throttledCodex.structuredContent?.objectValue?["refreshed"] == .bool(false))
        #expect(throttledCodex.structuredContent?.objectValue?["throttled"] == .bool(true))
        #expect(throttledCodex.structuredContent?.objectValue?["retryAfterSeconds"] == .integer(10))

        let agDuringCodexCooldown = await service.refreshUsage(provider: "antigravity")
        #expect(!agDuringCodexCooldown.isError)
        #expect(agDuringCodexCooldown.structuredContent?.objectValue?["refreshed"] == .bool(true))
        #expect(await recorder.providers == [.codex, .antigravity])

        clock.current = clock.current.addingTimeInterval(15)
        let codexAfterCooldown = await service.refreshUsage(provider: "codex")
        #expect(codexAfterCooldown.structuredContent?.objectValue?["refreshed"] == .bool(true))
        #expect(await recorder.providers == [.codex, .antigravity, .codex])

        let unknownProvider = await service.refreshUsage(provider: "nonexistent")
        #expect(unknownProvider.isError)

        let disabledProvider = await service.refreshUsage(provider: "claude")
        #expect(disabledProvider.isError)
    }

    @Test
    func `live loopback server serves health, MCP tool calls, and rejects external Origin`() async throws {
        let backend = StubMCPBackend()
        let dispatcher = UsageBarMCPDispatcher(serverVersion: "0.85.0", backend: backend)
        let server = UsageBarMCPServer(port: 0, dispatcher: dispatcher)
        defer { server.stop() }

        let boundPort = try #require(await server.startAndWaitUntilReady())
        let baseURL = try #require(URL(string: "http://127.0.0.1:\(boundPort)"))

        let (healthData, healthResponse) = try await URLSession.shared.data(
            from: baseURL.appendingPathComponent("health"))
        #expect((healthResponse as? HTTPURLResponse)?.statusCode == 200)
        let healthJSON = try JSONDecoder().decode(UsageBarMCPJSONValue.self, from: healthData)
        #expect(healthJSON.objectValue?["ok"] == .bool(true))

        var evilRequest = URLRequest(url: baseURL.appendingPathComponent("mcp"))
        evilRequest.httpMethod = "POST"
        evilRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        evilRequest.setValue("https://evil.example", forHTTPHeaderField: "Origin")
        evilRequest.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)
        let (_, evilResponse) = try await URLSession.shared.data(for: evilRequest)
        #expect((evilResponse as? HTTPURLResponse)?.statusCode == 403)

        var mcpRequest = URLRequest(url: baseURL.appendingPathComponent("mcp"))
        mcpRequest.httpMethod = "POST"
        mcpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        mcpRequest.httpBody = Data(
            (#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":"#
                + #"{"name":"read_usage","arguments":{"provider":"codex"}}}"#)
                .utf8)
        let (mcpData, mcpResponse) = try await URLSession.shared.data(for: mcpRequest)
        #expect((mcpResponse as? HTTPURLResponse)?.statusCode == 200)
        let mcpJSON = try JSONDecoder().decode(UsageBarMCPJSONValue.self, from: mcpData)
        let structured = mcpJSON.objectValue?["result"]?.objectValue?["structuredContent"]?.objectValue
        guard case let .array(accounts) = structured?["accounts"] else {
            Issue.record("Expected structured accounts array")
            return
        }
        #expect(accounts.count == 1)
        #expect(accounts.first?.objectValue?["label"]?.stringValue == "Main")
    }
}
