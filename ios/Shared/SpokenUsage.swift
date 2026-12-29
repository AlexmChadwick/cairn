import Foundation

/// What VoiceOver reads for a meter. The screen keeps compact text ("66%", "2h 5m"); speech
/// spells it out so it reads "66 percent used, resets in 2 hours and 5 minutes".
enum SpokenUsage: Sendable {
    /// `isRemaining` says whether a bare number counts what is left rather than what is used.
    static func amount(_ text: String, isRemaining: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let spoken = trimmed.replacingOccurrences(of: "%", with: " percent")
        let lower = trimmed.lowercased()
        if lower.contains("left") || lower.contains("used") || lower.contains("remaining") { return spoken }
        return spoken + (isRemaining ? " left" : " used")
    }

    /// "Claude Weekly, 92 percent used". `showsUsed` is nil when the reading does not say.
    static func bar(
        providerName: String, title: String, fraction: Double, isEmptyTrack: Bool, showsUsed: Bool?
    ) -> String {
        if isEmptyTrack { return "\(providerName) \(title), used up" }
        let percent = UsageFormat.percent(fraction)
        guard let showsUsed else { return "\(providerName) \(title), \(percent)" }
        return "\(providerName) \(title), " + amount(percent, isRemaining: !showsUsed)
    }

    /// "2 days and 3 hours", "1 hour and 8 minutes", "12 minutes". Mirrors the rounding of
    /// `UsageFormat.compactDuration`, so what is read matches what is shown.
    static func duration(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0, seconds < 1e12 else { return nil }
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        var parts: [String] = []
        if days > 0 {
            parts.append(unit(days, "day"))
            if hours > 0 { parts.append(unit(hours, "hour")) }
        } else if hours > 0 {
            parts.append(unit(hours, "hour"))
            if minutes > 0 { parts.append(unit(minutes, "minute")) }
        } else {
            parts.append(unit(minutes, "minute"))
        }
        return parts.joined(separator: " and ")
    }

    static func reset(at date: Date?, now: Date, clock: Bool, calendar: Calendar = .current) -> String? {
        guard let date else { return nil }
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0 else { return "resets soon" }
        if clock { return "resets " + clockPhrase(date, now: now, calendar: calendar) }
        guard let spoken = duration(remaining) else { return "resets soon" }
        return "resets in " + spoken
    }

    private static func clockPhrase(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        let time = date.formatted(date: .omitted, time: .shortened)
        if days <= 0 { return "at " + time }
        if days < 7 { return date.formatted(.dateTime.weekday(.wide)) + " at " + time }
        return "on " + date.formatted(.dateTime.month(.wide).day())
    }

    private static func unit(_ count: Int, _ name: String) -> String {
        count == 1 ? "1 \(name)" : "\(count) \(name)s"
    }
}
