import Foundation

enum CairnISO8601 {
    static func string(from date: Date) -> String {
        formatter(fractionalSeconds: true).string(from: date)
    }

    static func date(from value: String) -> Date? {
        var s = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix(" UTC") { s = s.dropLast(4) + "Z" }
        if let match = s.prefixMatch(of: /(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})?/) {
            let (_, day, time, digits, zone) = match.output
            // The written day has to exist. A lenient parser would turn 2026-02-31 into March.
            guard utcDay(from: String(day)) != nil else { return nil }
            if match.range.upperBound == s.endIndex {
                let fraction = digits.map { "." + $0.prefix(3) + String(repeating: "0", count: max(0, 3 - $0.count)) } ?? ""
                s = "\(day)T\(time)\(fraction)\(zone ?? "Z")"
            } else {
                s = "\(day)T\(s[time.startIndex...])"
            }
        }
        return formatter(fractionalSeconds: true).date(from: s) ?? formatter(fractionalSeconds: false).date(from: s)
    }

    // ISO8601DateFormatter is expensive to construct and is hit on every snapshot decode and
    // encode, so the two fixed configurations are built once. `ISO8601DateFormatter` is thread-safe for
    // parsing/formatting, and parsing here runs on the main-actor refresh path; `nonisolated(unsafe)`
    // shares the immutable instances without per-call allocation.
    private nonisolated(unsafe) static let fractionalFormatter = makeFormatter(fractionalSeconds: true)
    private nonisolated(unsafe) static let plainFormatter = makeFormatter(fractionalSeconds: false)

    private static func formatter(fractionalSeconds: Bool) -> ISO8601DateFormatter {
        fractionalSeconds ? fractionalFormatter : plainFormatter
    }

    /// `yyyy-MM-dd` at UTC midnight. A day the month does not have (February 31, or February 29
    /// outside a leap year) is nil. A lenient calendar would roll that day into the next month.
    static func utcDay(from iso: String) -> Date? {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month)
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        // The day is checked against the month's real length below, so this does not rely on
        // `Calendar.isLenient` (a lenient calendar would roll an impossible day forward).
        guard let monthDate = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let dayRange = calendar.range(of: .day, in: .month, for: monthDate),
              dayRange.contains(day)
        else { return nil }
        return calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: 0, minute: 0, second: 0
        ))
    }

    private static func makeFormatter(fractionalSeconds: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractionalSeconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter
    }
}
