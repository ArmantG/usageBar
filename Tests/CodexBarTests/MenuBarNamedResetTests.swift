import Foundation
import Testing
@testable import CodexBar
@testable import CodexBarCore

extension MenuBarLayoutRendererTests {
    @Test
    func `named countdown palette includes dynamically reported Antigravity buckets`() {
        let id = "antigravity-quota-summary-synthetic-daily"
        let snapshot = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [NamedRateWindow(
                id: id,
                title: "Synthetic daily",
                window: RateWindow(
                    usedPercent: 20,
                    windowMinutes: 1440,
                    resetsAt: self.now.addingTimeInterval(300),
                    resetDescription: nil))],
            updatedAt: self.now)
        let tokens = MenuBarLayoutNamedExtra.availableResetTokens(provider: .antigravity, snapshot: snapshot)
        #expect(tokens == [.extraResetCountdown(id: id)])
        #expect(tokens.first?.editorLabel(provider: .antigravity, snapshot: snapshot) == "Synthetic daily: Resets in")
    }

    @Test(arguments: [false, true])
    func `named Antigravity countdowns pin both lines to their quota`(statusLine: Bool) throws {
        let snapshot = try self.namedResetSnapshot(statusLine: statusLine)
        let layout = try self.namedResetLayout()
        let output = MenuBarLayoutRenderer().render(
            layout: layout, data: self.namedResetData(snapshot), icon: nil, options: self.options(showUsed: false))
        let lines = output.attributedTitle.string.components(separatedBy: "\n")
        #expect(lines.count == 2)
        #expect(lines[0].contains("99%") && lines[0].hasSuffix("in 4h 53m"))
        #expect(lines[1].contains("91%") && lines[1].hasSuffix("in 7d"))
        #expect(!output.attributedTitle.string.contains("43m"))
        let token = try self.namedResetToken("gemini-5h")
        #expect(token.editorLabel(provider: .antigravity) == "Gemini 5-hour: Resets in")
        let persisted = try MenuBarLayoutPersistence.encoded(layout)
        #expect(try JSONDecoder().decode(MenuBarLayout.self, from: persisted.current) == layout)
        #expect(token.v7Compatible == .hidden)
    }

    @Test(arguments: [false, true])
    func `missing named resets omit the timer and separator without borrowing a family`(statusLine: Bool) throws {
        let snapshot = try self.namedResetSnapshot(statusLine: statusLine, missingSessionReset: true)
        let token = try self.namedResetToken("gemini-5h")
        let data = self.namedResetData(snapshot)
        let output = MenuBarLayoutRenderer().render(
            layout: MenuBarLayout(lines: [[
                .extraPercent(id: "antigravity-quota-summary-gemini-5h"),
                .separatorDot,
                token,
            ]]),
            data: data,
            icon: nil,
            options: self.options(showUsed: false))
        #expect(output.attributedTitle.string == "G 5h 99%")
        #expect(MenuBarLayoutRenderer.resolvedDisplayToken(token, data: data, conditionals: [:], outcomes: [:]) == nil)
        let signature = MenuBarLayoutRenderExtra.signature(tokens: [token], provider: .antigravity, snapshot: snapshot)
        #expect(try signature != MenuBarLayoutRenderExtra.signature(
            tokens: [token], provider: .antigravity, snapshot: self.namedResetSnapshot(statusLine: statusLine)))
    }

    @Test
    func `named reset clocks refresh only when their displayed countdown changes`() throws {
        let snapshot = try self.namedResetSnapshot(statusLine: false, sessionDelay: 410)
        let data = self.namedResetData(snapshot)
        let layout = try MenuBarLayout(lines: [[self.namedResetToken("gemini-5h")]])
        let renderer = MenuBarLayoutRenderer()
        let first = renderer.render(layout: layout, data: data, icon: nil, options: self.options())
        let same = renderer.render(
            layout: layout, data: data, icon: nil, options: self.options(now: self.now.addingTimeInterval(20)))
        let next = renderer.render(
            layout: layout, data: data, icon: nil, options: self.options(now: self.now.addingTimeInterval(51)))
        #expect(first.attributedTitle.string == "in 7m")
        #expect(first.attributedTitle === same.attributedTitle)
        #expect(next.attributedTitle.string == "in 6m")
        #expect(first.attributedTitle !== next.attributedTitle)
    }

    @Test(arguments: [false, true])
    func `two saved Antigravity accounts with identical percents keep distinct reset countdowns`(
        statusLine: Bool) throws
    {
        let accountASnapshot = try self.namedResetSnapshot(
            statusLine: statusLine,
            sessionDelay: 293 * 60,
            weeklyDelay: 7 * 86400)
        let accountBSnapshot = try self.namedResetSnapshot(
            statusLine: statusLine,
            sessionDelay: 75 * 60,
            weeklyDelay: 3 * 86400)
        let layout = try self.namedResetLayout()
        let renderer = MenuBarLayoutRenderer()

        let outputA = renderer.render(
            layout: layout,
            data: self.namedResetData(accountASnapshot, accountLabel: "Main"),
            icon: nil,
            options: self.options(showUsed: false))
        let outputB = renderer.render(
            layout: layout,
            data: self.namedResetData(accountBSnapshot, accountLabel: "Secondary"),
            icon: nil,
            options: self.options(showUsed: false))
        // Even with personal labels hidden (nil accountLabel), identical percentages with different resets must not
        // alias.
        let outputBHidden = renderer.render(
            layout: layout,
            data: self.namedResetData(accountBSnapshot, accountLabel: nil),
            icon: nil,
            options: self.options(showUsed: false))

        let linesA = outputA.attributedTitle.string.components(separatedBy: "\n")
        let linesB = outputB.attributedTitle.string.components(separatedBy: "\n")
        let linesBHidden = outputBHidden.attributedTitle.string.components(separatedBy: "\n")

        #expect(linesA.count == 2)
        #expect(linesA[0].contains("99%") && linesA[0].hasSuffix("in 4h 53m"))
        #expect(linesA[1].contains("91%") && linesA[1].hasSuffix("in 7d"))

        #expect(linesB.count == 2)
        #expect(linesB[0].contains("99%") && linesB[0].hasSuffix("in 1h 15m"))
        #expect(linesB[1].contains("91%") && linesB[1].hasSuffix("in 3d"))
        #expect(linesBHidden == linesB)
        #expect(outputA.attributedTitle !== outputB.attributedTitle)
        #expect(outputA.attributedTitle !== outputBHidden.attributedTitle)

        let tokens = layout.flattenedTokens(conditionals: [])
        let sigA = MenuBarLayoutRenderExtra.signature(
            tokens: tokens,
            provider: .antigravity,
            snapshot: accountASnapshot)
        let sigB = MenuBarLayoutRenderExtra.signature(
            tokens: tokens,
            provider: .antigravity,
            snapshot: accountBSnapshot)
        #expect(sigA != nil && sigB != nil && sigA != sigB)
    }

    @Test(arguments: [false, true])
    func `missing or unavailable Antigravity quotas cannot borrow another saved account's data`(
        statusLine: Bool) throws
    {
        let accountASnapshot = try self.namedResetSnapshot(
            statusLine: statusLine,
            sessionDelay: 293 * 60,
            weeklyDelay: 7 * 86400)
        // Account B has a valid 3p family (43m) and an available gemini-5h percent without a reset,
        // while gemini-weekly is explicitly unavailable (usageKnown: false) and a synthetic placeholder is absent.
        let accountBBase = try self.namedResetSnapshot(statusLine: statusLine, missingSessionReset: true)
        let accountBExtras: [NamedRateWindow] = (accountBBase.extraRateWindows ?? []).map { item in
            guard item.id == "antigravity-quota-summary-gemini-weekly" else { return item }
            return NamedRateWindow(
                id: item.id,
                title: item.title,
                window: RateWindow(
                    usedPercent: 0,
                    windowMinutes: item.window.windowMinutes,
                    resetsAt: self.now.addingTimeInterval(5 * 86400),
                    resetDescription: nil),
                usageKnown: false)
        }
        let accountBSnapshot = UsageSnapshot(
            primary: accountBBase.primary,
            secondary: accountBBase.secondary,
            tertiary: accountBBase.tertiary,
            extraRateWindows: accountBExtras,
            updatedAt: self.now)

        let layout = try self.namedResetLayout()
        let renderer = MenuBarLayoutRenderer()

        // Prime renderer cache with Account A's populated quotas and countdowns.
        let outputA = renderer.render(
            layout: layout,
            data: self.namedResetData(accountASnapshot, accountLabel: "Main"),
            icon: nil,
            options: self.options(showUsed: false))
        #expect(outputA.attributedTitle.string.contains("in 4h 53m"))
        #expect(outputA.attributedTitle.string.contains("in 7d"))

        let dataB = self.namedResetData(accountBSnapshot, accountLabel: "Secondary")
        let outputB = renderer.render(
            layout: layout,
            data: dataB,
            icon: nil,
            options: self.options(showUsed: false))
        let linesB = outputB.attributedTitle.string.components(separatedBy: "\n")
        #expect(linesB.count == 2)
        #expect(linesB[0] == "5h 99%")
        #expect(linesB[1].hasSuffix("–"))
        #expect(!outputB.attributedTitle.string.contains("4h 53m"))
        #expect(!outputB.attributedTitle.string.contains("7d"))
        #expect(!outputB.attributedTitle.string.contains("5d"))
        #expect(!outputB.attributedTitle.string.contains("43m"))
        #expect(!outputB.attributedTitle.string.contains("91%"))

        let sessionTimer = try self.namedResetToken("gemini-5h")
        let weeklyTimer = try self.namedResetToken("gemini-weekly")
        #expect(MenuBarLayoutRenderer.resolvedDisplayToken(
            sessionTimer, data: dataB, conditionals: [:], outcomes: [:]) == nil)
        #expect(MenuBarLayoutRenderer.resolvedDisplayToken(
            weeklyTimer, data: dataB, conditionals: [:], outcomes: [:]) == nil)

        // Also verify an account with completely omitted extraRateWindows cannot borrow Account A's data.
        let emptyAccountSnapshot = UsageSnapshot(
            primary: nil,
            secondary: nil,
            extraRateWindows: [],
            updatedAt: self.now)
        let emptyData = self.namedResetData(emptyAccountSnapshot, accountLabel: "Tertiary")
        let outputEmpty = renderer.render(
            layout: layout,
            data: emptyData,
            icon: nil,
            options: self.options(showUsed: false))
        #expect(!outputEmpty.attributedTitle.string.contains("99%"))
        #expect(!outputEmpty.attributedTitle.string.contains("91%"))
        #expect(!outputEmpty.attributedTitle.string.contains("4h 53m"))
        #expect(!outputEmpty.attributedTitle.string.contains("7d"))
        #expect(MenuBarLayoutRenderer.resolvedDisplayToken(
            sessionTimer, data: emptyData, conditionals: [:], outcomes: [:]) == nil)
        #expect(MenuBarLayoutRenderer.resolvedDisplayToken(
            weeklyTimer, data: emptyData, conditionals: [:], outcomes: [:]) == nil)

        let tokens = layout.flattenedTokens(conditionals: [])
        #expect(MenuBarLayoutRenderExtra.signature(tokens: tokens, provider: .antigravity, snapshot: accountASnapshot)
            != MenuBarLayoutRenderExtra.signature(tokens: tokens, provider: .antigravity, snapshot: accountBSnapshot))
    }

    private func namedResetToken(_ bucket: String) throws -> MenuBarLayoutToken {
        try JSONDecoder().decode(MenuBarLayoutToken.self, from: Data(
            #"{"extraResetCountdown":{"id":"antigravity-quota-summary-\#(bucket)"}}"#.utf8))
    }

    private func namedResetLayout() throws -> MenuBarLayout {
        try MenuBarLayout(lines: ["gemini-5h", "gemini-weekly"].map { bucket in
            let timer = try self.namedResetToken(bucket)
            return [.extraPercent(id: "antigravity-quota-summary-" + bucket), .separatorDot, timer]
        })
    }

    private func namedResetData(_ snapshot: UsageSnapshot, accountLabel: String? = nil) -> MenuBarLayoutRenderData {
        let otherFamily = snapshot.extraRateWindows?.first { $0.id == "antigravity-quota-summary-3p-5h" }?.window
        return self.data(
            automaticUsedPercent: otherFamily?.usedPercent ?? 0,
            provider: .antigravity,
            automaticResetAt: otherFamily?.resetsAt,
            accountLabel: accountLabel,
            extraRateWindows: (snapshot.extraRateWindows ?? []).map(MenuBarLayoutRenderExtra.init))
    }

    private func namedResetSnapshot(
        statusLine: Bool,
        missingSessionReset: Bool = false,
        sessionDelay: TimeInterval = 293 * 60,
        weeklyDelay: TimeInterval = 7 * 86400) throws -> UsageSnapshot
    {
        let buckets: [(String, Double, TimeInterval?)] = [
            ("gemini-5h", 0.99, missingSessionReset ? nil : sessionDelay),
            ("gemini-weekly", 0.91, weeklyDelay),
            ("3p-5h", 0.88, 43 * 60),
            ("3p-weekly", 0.89, 3 * 86400),
        ]
        let formatter = ISO8601DateFormatter()
        if statusLine {
            let quota = Dictionary(uniqueKeysWithValues: buckets.map { id, fraction, delay in
                var value: [String: Any] = ["remaining_fraction": fraction]
                if let delay { value["reset_time"] = formatter.string(from: self.now.addingTimeInterval(delay)) }
                return (id, value)
            })
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let file = directory.appendingPathComponent("statusline.json")
            try AntigravityStatusLine.capture(
                JSONSerialization.data(withJSONObject: ["quota": quota]),
                at: self.now,
                to: file)
            return try AntigravityStatusLine.read(from: file).usage(updatedAt: self.now)
        }
        let groups = ["gemini", "3p"].map { family in
            [
                "displayName": family == "gemini" ? "Gemini Models" : "Claude and GPT models",
                "buckets": buckets.filter { $0.0.hasPrefix(family) }.map { id, fraction, delay in
                    var bucket: [String: Any] = [
                        "bucketId": id,
                        "displayName": id.hasSuffix("5h") ? "Five Hour Limit" : "Weekly Limit",
                        "remaining": ["remainingFraction": fraction],
                    ]
                    if let delay { bucket["resetTime"] = formatter.string(from: self.now.addingTimeInterval(delay)) }
                    return bucket
                },
            ] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "status": "SUCCESS", "command": ["name": "usage", "data": ["groups": groups]],
        ])
        return try AntigravityStatusProbe.parseCLIUsageReport(data).toUsageSnapshot()
    }
}
