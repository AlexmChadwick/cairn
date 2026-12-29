import Foundation

/// Decode-only mirrors of the payloads Cairn for Mac publishes to CloudKit (one `DeviceUsage`
/// record per Mac, `snapshot` and `history` byte fields). The wire contract is the schema string
/// inside each payload, `cairn.snapshot.v1` and `cairn.history.v1`, written by `SyncDocumentBuilder`.
/// Decoding ignores keys it does not render, so an additive Mac change does not break this app.
/// A schema bump surfaces as an update notice instead of wrong numbers.
enum SyncWire {
    static let historySchemas: Set<String> = ["cairn.history.v1"]
    static let snapshotSchemas: Set<String> = ["cairn.snapshot.v1"]

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func isDayKey(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[2].allSatisfy({ $0.isASCII && $0.isNumber }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month)
        else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let monthDate = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let dayRange = calendar.range(of: .day, in: .month, for: monthDate)
        else { return false }
        return dayRange.contains(day)
    }

    /// Midnight at the start of a `yyyy-MM-dd` key in `timeZone`, or nil when that calendar day does
    /// not exist there.
    static func startOfDay(_ key: String, timeZone: TimeZone) -> Date? {
        guard isDayKey(key) else { return nil }
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0))
        else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        return date
    }

    /// The phone's calendar day for one provider day, or nil when that day has not started or falls
    /// outside the last 31 phone days.
    ///
    /// History keys are dates in the provider's time zone. A day that is already underway is anchored
    /// at `now`, so a provider zone that has rolled to the next date still counts on the phone's
    /// current day. A key that matches the phone's today but has not started in the provider zone is
    /// left out.
    static func phoneDay(
        forHistoryDay key: String,
        accountTimeZone: TimeZone,
        phoneTimeZone: TimeZone,
        now: Date
    ) -> String? {
        guard let start = startOfDay(key, timeZone: accountTimeZone), start <= now else { return nil }
        var accountCalendar = Calendar(identifier: .gregorian)
        accountCalendar.timeZone = accountTimeZone
        var phoneCalendar = Calendar(identifier: .gregorian)
        phoneCalendar.timeZone = phoneTimeZone
        guard let end = accountCalendar.date(byAdding: .day, value: 1, to: start),
              let earliest = phoneCalendar.date(byAdding: .day, value: -30, to: phoneCalendar.startOfDay(for: now)),
              end > earliest
        else { return nil }
        let anchor = now < end ? min(max(now, start), end.addingTimeInterval(-1)) : start.addingTimeInterval(12 * 60 * 60)
        guard anchor >= earliest, anchor <= now else { return nil }
        return dayString(from: anchor, timeZone: phoneTimeZone)
    }

    static func dayString(from date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct DisplaySettings: Decodable, Equatable, Hashable, Sendable {
    /// `used` or `remaining`.
    var showUsageAs: String
    /// `relative` or `absolute`.
    var resetTimes: String
    var warning: Int
    var critical: Int
    var paceMarks: Bool
    var burningFast: Bool
    var useItOrLoseIt: Bool

    var showsUsed: Bool { showUsageAs == "used" }
    var showsClockTimes: Bool { resetTimes == "absolute" }
}

struct SnapshotDocument: Decodable, Equatable, Hashable, Sendable {
    struct Family: Decodable, Equatable, Hashable, Sendable {
        var kind: String
        var name: String
        var accounts: [Account]
    }

    struct Account: Decodable, Equatable, Hashable, Sendable, Identifiable {
        var id: String
        var label: String?
        var plan: String?
        var refreshedAt: Date?
        var problem: String?
        var isWaiting: Bool
        var lines: [Line]
    }

    struct Line: Decodable, Equatable, Hashable, Sendable, Identifiable {
        var id: String
        var title: String
        var kind: String
        var used: Double
        var limit: Double?
        var resetsAt: Date?
        var periodDurationMs: Int?
        var usedText: String
        var leftText: String?
        var figures: [String]?
        var sessionStart: String?
        var balance: Double?
        var isPinned: Bool
        var isBurningFast: Bool

        var isBounded: Bool { limit != nil }
    }

    var schema: String
    var deviceID: String
    var deviceName: String
    var updatedAt: Date
    var display: DisplaySettings
    var families: [Family]
}

struct HistoryDocument: Decodable, Equatable, Hashable, Sendable {
    struct Account: Decodable, Equatable, Hashable, Sendable {
        var id: String
        var kind: String
        var timeZone: String
        var days: [String: DayTotals]
    }

    var schema: String
    var deviceID: String
    var deviceName: String
    var updatedAt: Date
    var accounts: [Account]
}

/// One provider day. Unknown measures stay in `values` and are not priced or summed into tokens.
struct DayTotals: Decodable, Equatable, Hashable, Sendable {
    var values: [String: Double]

    var spend: Double? { finite(values["spend"]) }
    var tokens: Double? { finite(values["tokens"]) }

    private func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }
}

extension SyncWire {
    static func isValid(_ snapshot: SnapshotDocument) -> Bool {
        guard !snapshot.deviceID.isEmpty, !snapshot.deviceName.isEmpty else { return false }
        guard snapshot.display.warning >= 0, snapshot.display.critical >= 0 else { return false }
        for family in snapshot.families {
            guard !family.kind.isEmpty else { return false }
            for account in family.accounts {
                guard !account.id.isEmpty else { return false }
                for line in account.lines {
                    guard !line.id.isEmpty, line.used.isFinite, line.used >= 0 else { return false }
                    if let limit = line.limit, !limit.isFinite || limit < 0 { return false }
                    if let balance = line.balance, !balance.isFinite { return false }
                }
            }
        }
        return true
    }

    static func isValid(_ history: HistoryDocument) -> Bool {
        guard !history.deviceID.isEmpty else { return false }
        for account in history.accounts {
            guard !account.id.isEmpty, TimeZone(identifier: account.timeZone) != nil else { return false }
            for (day, totals) in account.days {
                guard isDayKey(day) else { return false }
                for value in totals.values.values where !value.isFinite || value < 0 {
                    return false
                }
            }
        }
        return true
    }
}
