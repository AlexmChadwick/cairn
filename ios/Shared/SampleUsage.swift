import Foundation

#if DEBUG
/// Debug-only fixtures for judging meters, Priority, All Usage, and widgets.
/// Enabled with the `-CairnSampleData` launch argument. Omitted from Release builds.
enum SampleUsage {
    static let argument = "-CairnSampleData"
    static let deviceID = "alex-mbp"
    static let deviceName = "Alex’s MacBook Pro"

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static func fetchResult(now: Date = Date(), timeZone: TimeZone = .current) -> UsageSyncReader.FetchResult {
        let snapshot = snapshot(now: now)
        let history = history(now: now, timeZone: timeZone)
        return UsageSyncReader.FetchResult(
            devices: [DeviceUsage(snapshot: snapshot, history: history)],
            combined: UsageSyncReader.combine([history], now: now, timeZone: timeZone),
            unreadableNotice: nil,
            unreadableHistories: 0,
            historyCount: 1
        )
    }

    static func accountIDs() -> [String] {
        snapshot(now: Date()).families.flatMap(\.accounts).map(\.id)
    }

    static func snapshot(now: Date) -> SnapshotDocument {
        let week = 7 * MeterMath.dayMs
        let month = 30 * MeterMath.dayMs
        let session = 5 * 3_600_000
        let display = DisplaySettings(
            showUsageAs: "remaining", resetTimes: "relative", warning: 30, critical: 10,
            paceMarks: true, burningFast: true, useItOrLoseIt: true
        )
        return SnapshotDocument(
            schema: "cairn.snapshot.v1",
            deviceID: deviceID,
            deviceName: deviceName,
            updatedAt: now.addingTimeInterval(-4 * 60),
            display: display,
            families: [
                family(
                    kind: "claude", name: "Claude",
                    account: account(
                        id: "claude-personal", label: "Personal", plan: "Max", now: now,
                        lines: [
                            percent(
                                id: "claude-weekly", title: "Weekly", used: 93, limit: 100,
                                resets: now.addingTimeInterval(2 * 86_400 + 6 * 3_600), periodMs: week
                            ),
                            percent(
                                id: "claude-session", title: "Session", used: 38, limit: 100,
                                resets: now.addingTimeInterval(2 * 3_600 + 45 * 60), periodMs: session
                            ),
                        ]
                    )
                ),
                family(
                    kind: "codex", name: "ChatGPT",
                    account: account(
                        id: "codex-plus", label: "Work", plan: "Plus", now: now,
                        lines: [
                            percent(
                                id: "codex-weekly", title: "Weekly", used: 100, limit: 100,
                                resets: now.addingTimeInterval(1 * 86_400 + 5 * 3_600), periodMs: week
                            ),
                            percent(
                                id: "codex-session", title: "Session", used: 22, limit: 100,
                                resets: now.addingTimeInterval(4 * 3_600 + 40 * 60), periodMs: session
                            ),
                        ]
                    )
                ),
                family(
                    kind: "antigravity", name: "Antigravity",
                    account: account(
                        id: "gemini-pro", label: "Gemini", plan: "Google AI Pro", now: now,
                        lines: [
                            percent(
                                id: "gemini-weekly", title: "Weekly", used: 48, limit: 100,
                                resets: now.addingTimeInterval(3 * 86_400 + 10 * 3_600), periodMs: week
                            ),
                        ]
                    )
                ),
                family(
                    kind: "copilot", name: "Copilot",
                    account: account(
                        id: "copilot-pro", label: "GitHub", plan: "Pro", now: now,
                        lines: [
                            count(
                                id: "copilot-premium", title: "Premium Requests", used: 320, limit: 500,
                                resets: now.addingTimeInterval(8 * 86_400), periodMs: month
                            ),
                        ]
                    )
                ),
                family(
                    kind: "cursor", name: "Cursor",
                    account: account(
                        id: "cursor-pro", label: "", plan: "Pro", now: now,
                        lines: [
                            percent(
                                id: "cursor-fast", title: "Fast Requests", used: 35, limit: 100,
                                resets: now.addingTimeInterval(4 * 86_400 + 2 * 3_600), periodMs: week,
                                pinned: true
                            ),
                        ]
                    )
                ),
                family(
                    kind: "mistral", name: "Mistral",
                    account: account(
                        id: "mistral-enterprise", label: "Enterprise", plan: "Enterprise", now: now,
                        lines: [
                            dollars(
                                id: "mistral-spend", title: "Monthly Spend", used: 87, limit: 150,
                                resets: now.addingTimeInterval(12 * 86_400), periodMs: month
                            ),
                        ]
                    )
                ),
                family(
                    kind: "kagi", name: "Kagi",
                    account: account(
                        id: "kagi-professional", label: "Professional", plan: "Professional", now: now,
                        lines: [
                            count(
                                id: "kagi-searches", title: "Searches", used: 280, limit: 1_000,
                                resets: now.addingTimeInterval(18 * 86_400), periodMs: month
                            ),
                            percent(
                                id: "kagi-assistant", title: "Assistant", used: 41, limit: 100,
                                resets: now.addingTimeInterval(3 * 86_400 + 8 * 3_600), periodMs: week
                            ),
                            SnapshotDocument.Line(
                                id: "kagi-balance", title: "Account Balance", kind: "dollars",
                                used: 24.50, limit: nil, resetsAt: nil, periodDurationMs: nil,
                                usedText: "$24.50", leftText: nil, figures: ["$24.50"],
                                sessionStart: nil, balance: 24.50, isPinned: false, isBurningFast: false
                            ),
                        ]
                    )
                ),
            ]
        )
    }

    private static func history(now: Date, timeZone: TimeZone) -> HistoryDocument {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = UsageSyncReader.dayFormatter(timeZone)
        func days(tokens start: Double, spend: Double?) -> [String: DayTotals] {
            var result: [String: DayTotals] = [:]
            for offset in 0...30 {
                guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                let wave = sin(Double(offset) * 0.45)
                let tokens = max(8_000, start + wave * 22_000 + Double((offset * 3_100) % 17_000))
                let daySpend: Double? = spend.map { $0 * (0.55 + 0.45 * (wave + 1) / 2) }
                var values = ["tokens": tokens.rounded()]
                if let daySpend { values["spend"] = (daySpend * 100).rounded() / 100 }
                result[formatter.string(from: date)] = DayTotals(values: values)
            }
            return result
        }
        return HistoryDocument(
            schema: "cairn.history.v1",
            deviceID: deviceID,
            deviceName: deviceName,
            updatedAt: now.addingTimeInterval(-4 * 60),
            accounts: [
                HistoryDocument.Account(id: "claude-personal", kind: "claude", timeZone: timeZone.identifier, days: days(tokens: 48_000, spend: nil)),
                HistoryDocument.Account(id: "codex-plus", kind: "codex", timeZone: timeZone.identifier, days: days(tokens: 62_000, spend: nil)),
                HistoryDocument.Account(id: "gemini-pro", kind: "antigravity", timeZone: timeZone.identifier, days: days(tokens: 31_000, spend: nil)),
                HistoryDocument.Account(id: "copilot-pro", kind: "copilot", timeZone: timeZone.identifier, days: days(tokens: 18_000, spend: nil)),
                HistoryDocument.Account(id: "cursor-pro", kind: "cursor", timeZone: timeZone.identifier, days: days(tokens: 27_000, spend: 4.20)),
                HistoryDocument.Account(id: "mistral-enterprise", kind: "mistral", timeZone: timeZone.identifier, days: days(tokens: 14_000, spend: 2.80)),
                HistoryDocument.Account(id: "kagi-professional", kind: "kagi", timeZone: timeZone.identifier, days: days(tokens: 2_400, spend: nil)),
            ]
        )
    }

    private static func family(kind: String, name: String, account: SnapshotDocument.Account) -> SnapshotDocument.Family {
        SnapshotDocument.Family(kind: kind, name: name, accounts: [account])
    }

    private static func account(
        id: String, label: String, plan: String, now: Date, lines: [SnapshotDocument.Line]
    ) -> SnapshotDocument.Account {
        SnapshotDocument.Account(
            id: id, label: label, plan: plan, refreshedAt: now.addingTimeInterval(-4 * 60),
            problem: nil, isWaiting: false, lines: lines
        )
    }

    private static func percent(
        id: String, title: String, used: Double, limit: Double, resets: Date, periodMs: Int, pinned: Bool = false
    ) -> SnapshotDocument.Line {
        SnapshotDocument.Line(
            id: id, title: title, kind: "percent", used: used, limit: limit, resetsAt: resets,
            periodDurationMs: periodMs, usedText: "\(Int(used.rounded()))%",
            leftText: "\(Int((limit - used).rounded()))%", figures: nil, sessionStart: nil,
            balance: nil, isPinned: pinned, isBurningFast: false
        )
    }

    private static func count(
        id: String, title: String, used: Double, limit: Double, resets: Date, periodMs: Int
    ) -> SnapshotDocument.Line {
        let left = Int((limit - used).rounded())
        return SnapshotDocument.Line(
            id: id, title: title, kind: "count", used: used, limit: limit, resetsAt: resets,
            periodDurationMs: periodMs, usedText: "\(Int(used.rounded()))",
            leftText: "\(left) left", figures: nil, sessionStart: nil,
            balance: nil, isPinned: false, isBurningFast: false
        )
    }

    private static func dollars(
        id: String, title: String, used: Double, limit: Double, resets: Date, periodMs: Int
    ) -> SnapshotDocument.Line {
        SnapshotDocument.Line(
            id: id, title: title, kind: "dollars", used: used, limit: limit, resetsAt: resets,
            periodDurationMs: periodMs, usedText: UsageFormat.dollars(used),
            leftText: "\(UsageFormat.dollars(limit - used)) left", figures: nil, sessionStart: nil,
            balance: nil, isPinned: false, isBurningFast: false
        )
    }

    enum Scene: String, Equatable, Sendable {
        case data, empty, loading, error, signedOut, stale, offline, unreadable
    }

    struct DebugSnapshot: Equatable, Sendable {
        var result: UsageSyncReader.FetchResult?
        var lastError: String?
        var isOffline = false
        var isLoading = false
        var lastRefreshAt: Date?
    }

    static var scene: Scene {
        switch CairnDebugLaunch.argumentValue(CairnDebugLaunch.sampleStateArgument) {
        case "empty": .empty
        case "loading": .loading
        case "error": .error
        case "signedOut", "signed-out": .signedOut
        case "stale": .stale
        case "offline": .offline
        case "unreadable": .unreadable
        default: .data
        }
    }

    static func debugSnapshot(scene: Scene = scene, now: Date = Date(), timeZone: TimeZone = .current) -> DebugSnapshot {
        switch scene {
        case .data:
            return DebugSnapshot(result: fetchResult(now: now, timeZone: timeZone), lastError: nil, lastRefreshAt: now)
        case .empty:
            return DebugSnapshot(result: .init(), lastError: nil, lastRefreshAt: now)
        case .loading:
            return DebugSnapshot(result: .init(), lastError: nil, isLoading: true, lastRefreshAt: nil)
        case .error:
            return DebugSnapshot(
                result: .init(),
                lastError: UsageSyncReader.accountMessage(for: .temporarilyUnavailable),
                lastRefreshAt: now
            )
        case .signedOut:
            return DebugSnapshot(
                result: .init(),
                lastError: UsageSyncReader.accountMessage(for: .noAccount),
                lastRefreshAt: now
            )
        case .stale:
            let then = now.addingTimeInterval(-2 * 86_400)
            return DebugSnapshot(result: fetchResult(now: then, timeZone: timeZone), lastError: nil, lastRefreshAt: then)
        case .offline:
            let then = now.addingTimeInterval(-4 * 3_600)
            return DebugSnapshot(
                result: fetchResult(now: then, timeZone: timeZone),
                lastError: "Cairn is offline. Showing the last reading from iCloud.",
                isOffline: true,
                lastRefreshAt: then
            )
        case .unreadable:
            var result = fetchResult(now: now, timeZone: timeZone)
            let notice = UsageSyncReader.unreadableMessage
            result.unreadableNotice = notice
            result.unreadableHistories = 1
            return DebugSnapshot(result: result, lastError: notice, lastRefreshAt: now)
        }
    }

}
#endif
