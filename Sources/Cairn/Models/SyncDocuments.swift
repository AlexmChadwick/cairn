import Foundation

/// The two payloads this Mac publishes for Cairn for iPhone, one `DeviceUsage` record per Mac in the
/// user's private CloudKit database. Both are built from what the dashboard already shows: account
/// names, plans, limits, and provider-reported daily totals. Neither ever carries a credential, a
/// request, or a provider response body. The schema string is the wire contract; the iPhone app
/// decodes it with its own mirror in `ios/Shared/SyncWire.swift`.
enum SyncSchema {
    static let snapshot = "cairn.snapshot.v1"
    static let history = "cairn.history.v1"
}

/// This Mac's dashboard as it reads now, in the user's saved provider and account order.
struct SyncSnapshotDocument: Codable, Hashable, Sendable {
    /// The Display settings the phone follows, so its colors, marks, and Priority lists match this Mac.
    struct Display: Codable, Hashable, Sendable {
        /// `used` or `remaining`.
        var showUsageAs: String
        /// `relative` or `absolute`.
        var resetTimes: String
        var warning: Int
        var critical: Int
        var paceMarks: Bool
        var burningFast: Bool
        var useItOrLoseIt: Bool
    }

    struct Family: Codable, Hashable, Sendable {
        var kind: String
        var name: String
        var accounts: [Account]
    }

    struct Account: Codable, Hashable, Sendable {
        var id: String
        /// The account's name beside its provider's, or nil when it has none.
        var label: String?
        var plan: String?
        var refreshedAt: Date?
        /// Why the account needs the user, the same text Priority's Needs Attention shows.
        var problem: String?
        /// No first reading yet.
        var isWaiting: Bool
        var lines: [Line]
    }

    struct Line: Codable, Hashable, Sendable {
        var id: String
        var title: String
        var kind: MetricKind
        var used: Double
        /// Nil for a figure with no limit, such as a balance or a day's spend.
        var limit: Double?
        var resetsAt: Date?
        var periodDurationMs: Int?
        /// The amount as the Mac formats it under Used, like `48%`.
        var usedText: String
        /// The amount under Left, like `52%`, for a limit.
        var leftText: String?
        /// A figure without a limit, as All Usage shows it, like `$12.40 left`.
        var figures: [String]?
        /// `zeroUsage` or `missingResetDate`: what marks a session that hasn't started.
        var sessionStart: String?
        /// A balance's amount, which Priority lists under Used Up at exactly zero.
        var balance: Double?
        var isPinned: Bool
        var isBurningFast: Bool
    }

    var schema = SyncSchema.snapshot
    var deviceID: String
    var deviceName: String
    var updatedAt: Date
    var display: Display
    var families: [Family]
}

/// What each account's provider reported per day, for the phone's usage charts. Never estimated or priced.
struct SyncHistoryDocument: Codable, Hashable, Sendable {
    struct Account: Codable, Hashable, Sendable {
        var id: String
        var kind: String
        /// The time zone the provider's days are in.
        var timeZone: String
        /// `yyyy-MM-dd` to what the provider reported that day.
        var days: [String: UsageTotals]
    }

    var schema = SyncSchema.history
    var deviceID: String
    var deviceName: String
    var updatedAt: Date
    var accounts: [Account]
}

/// An account's read days, kept with its snapshot so the history payload can be built without a refresh.
struct DailyUsage: Codable, Hashable, Sendable {
    var timeZone: String
    var days: [String: UsageTotals]

    init(timeZone: String, days: [String: UsageTotals]) {
        self.timeZone = timeZone
        self.days = days
    }

    init?(_ history: UsageHistory) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = history.calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let days = Dictionary(
            history.days.filter { !$0.value.totals.values.isEmpty }.map { (formatter.string(from: $0.key), $0.value.totals) },
            uniquingKeysWith: { first, _ in first }
        )
        guard !days.isEmpty else { return nil }
        self.init(timeZone: history.calendar.timeZone.identifier, days: days)
    }
}

@MainActor
enum SyncDocumentBuilder {
    static func snapshot(
        dataStore: WidgetDataStore, layout: LayoutStore, deviceID: String, deviceName: String, now: Date
    ) -> SyncSnapshotDocument {
        let pinned = layout.state.priorityPinIDs
        let burningFast = dataStore.burningFast
        let families = dataStore.families(in: layout.displayGroups).map { family in
            SyncSnapshotDocument.Family(
                kind: family.provider.kind.rawValue,
                name: family.provider.displayName,
                accounts: family.accounts.map { account in
                    let problem = dataStore.problem(for: account.id)
                    return SyncSnapshotDocument.Account(
                        id: account.id,
                        label: account.provider.labelBesideName,
                        plan: dataStore.plan(for: account.id),
                        refreshedAt: dataStore.snapshots[account.id]?.refreshedAt,
                        problem: problem.map { LogRedaction.publishable($0) },
                        isWaiting: dataStore.snapshots[account.id] == nil && problem == nil,
                        lines: account.lines.map { line in
                            Self.line(line, isPinned: pinned.contains(line.id),
                                      isBurningFast: burningFast?.contains(line, now: now) ?? false)
                        }
                    )
                }
            )
        }
        return SyncSnapshotDocument(
            deviceID: deviceID,
            deviceName: deviceName,
            updatedAt: now,
            display: SyncSnapshotDocument.Display(
                showUsageAs: dataStore.meterStyle.rawValue,
                resetTimes: dataStore.resetDisplayMode.rawValue,
                warning: dataStore.priorityLimits.warning,
                critical: dataStore.priorityLimits.critical,
                paceMarks: dataStore.showsPaceMarks,
                burningFast: dataStore.showsBurningFast,
                useItOrLoseIt: dataStore.showsUseItOrLoseIt
            ),
            families: families
        )
    }

    static func history(
        dataStore: WidgetDataStore, layout: LayoutStore, deviceID: String, deviceName: String, now: Date
    ) -> SyncHistoryDocument {
        let accounts = layout.displayGroups.compactMap { group -> SyncHistoryDocument.Account? in
            guard let daily = dataStore.snapshots[group.provider.id]?.dailyUsage else { return nil }
            return SyncHistoryDocument.Account(
                id: group.provider.id, kind: group.provider.kind.rawValue, timeZone: daily.timeZone, days: daily.days
            )
        }
        return SyncHistoryDocument(deviceID: deviceID, deviceName: deviceName, updatedAt: now, accounts: accounts)
    }

    static func line(_ line: DashboardLine, isPinned: Bool, isBurningFast: Bool) -> SyncSnapshotDocument.Line {
        var data = line.data
        let isLimit = data.hasData && data.isBounded
        data.displayMode = .used
        let usedText = data.valueText
        data.displayMode = .remaining
        let leftText = isLimit ? data.valueText : nil
        let sessionStart: String? = switch data.sessionStartSignal {
        case .zeroUsage: "zeroUsage"
        case .missingResetDate: "missingResetDate"
        case nil: nil
        }
        return SyncSnapshotDocument.Line(
            id: line.id,
            title: data.title,
            kind: data.kind,
            used: data.used,
            limit: isLimit ? data.limit : nil,
            resetsAt: data.resetsAt,
            periodDurationMs: data.periodDurationMs,
            usedText: usedText,
            leftText: leftText,
            figures: isLimit ? nil : data.unboundedFigures,
            sessionStart: sessionStart,
            balance: line.descriptor.balance(in: data)?.number,
            isPinned: isPinned,
            isBurningFast: isBurningFast
        )
    }
}
