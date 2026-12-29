import Foundation

enum UsageFormat {
    static let imminent = "soon"

    static func dollars(_ value: Double) -> String {
        guard value.isFinite else { return "$0.00" }
        let digits = abs(value) >= 1_000 ? 0 : 2
        return "$" + value.formatted(.number.precision(.fractionLength(digits)))
    }

    static func tokens(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "0" }
        let magnitude = abs(value)
        switch magnitude {
        case 1_000_000_000...: return (value / 1_000_000_000).formatted(.number.precision(.fractionLength(1))) + "B"
        case 1_000_000...: return (value / 1_000_000).formatted(.number.precision(.fractionLength(1))) + "M"
        default: return value.formatted(.number.precision(.fractionLength(0...2)))
        }
    }

    /// A trend day's `yyyy-MM-dd` key as "Jul 12", for a chart bar's spoken label. An unreadable key is returned as it is.
    static func dayLabel(_ key: String, timeZone: TimeZone = .current) -> String {
        guard let date = UsageSyncReader.dayFormatter(timeZone).date(from: key) else { return key }
        return date.formatted(Date.FormatStyle(timeZone: timeZone).month(.abbreviated).day())
    }

    /// Countdown the Mac shows beside a bar: `18h`, `1h 8m`, `12m`, `2d 3h`, `2d`.
    static func compactDuration(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0, seconds < 1e12 else { return nil }
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        return "\(minutes)m"
    }

    static func reset(at date: Date?, now: Date, clock: Bool, calendar: Calendar = .current) -> String? {
        guard let date else { return nil }
        guard date.timeIntervalSince(now) > 0 else { return imminent }
        if clock { return compactClock(date, now: now, calendar: calendar) }
        return compactDuration(date.timeIntervalSince(now))
    }

    static func compactClock(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        let time = date.formatted(date: .omitted, time: .shortened)
        if days <= 0 { return time }
        if days < 7 {
            let weekday = date.formatted(.dateTime.weekday(.abbreviated))
            return "\(weekday) \(time)"
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    static func percent(_ share: Double) -> String {
        guard share.isFinite else { return "0%" }
        let clamped = min(max(share, 0), 1)
        return "\(Int((clamped * 100).rounded()))%"
    }
}
