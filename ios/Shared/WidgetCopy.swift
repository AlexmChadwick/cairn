import CoreGraphics
import Foundation

/// Sizes from the Human Interface Guidelines widget specifications for a 393×852 pt iPhone,
/// the narrow phone in that table. Wider phones (and the Duo outer display) give the same
/// families more room. Lock Screen inline is one system-drawn line, 234×26 pt. The circular
/// platter is 72×72 pt. Rectangular is 160×72 pt. Home Screen small is 158×158 pt and medium
/// is 338×158 pt, each inset by the system content margin.
enum WidgetBudget {
    static let inline = CGSize(width: 234, height: 26)
    static let circular = CGSize(width: 72, height: 72)
    /// Centered caption width inside the circular platter, after padding and the curve.
    static let circularCaptionWidth: CGFloat = 56
    static let rectangular = CGSize(width: 160, height: 72)
    static let rectangularStack: CGFloat = 36
    static let rectangularGap: CGFloat = 8
    static let small = CGSize(width: 158, height: 158)
    static let medium = CGSize(width: 338, height: 158)
    static let homeContentMargin: CGFloat = 16

    static var rectangularBarTextWidth: CGFloat {
        rectangular.width - rectangularStack - rectangularGap
    }

    static var smallContentWidth: CGFloat {
        small.width - homeContentMargin * 2
    }
}

/// Compact ages in the same units as `UsageFormat.compactDuration` (`3h`, `1h 30m`, `2d 3h`).
/// The circular caption keeps a single unit so it fits at caption size.
enum WidgetAge {
    static func phrase(from date: Date, to now: Date) -> String {
        guard let duration = UsageFormat.compactDuration(now.timeIntervalSince(date)) else { return "now" }
        return "\(duration) ago"
    }

    static func short(from date: Date, to now: Date) -> String {
        let token = unit(from: date, to: now)
        return token == "now" ? token : "\(token) ago"
    }

    static func unit(from date: Date, to now: Date) -> String {
        guard let parts = parts(from: date, to: now) else { return "now" }
        if parts.days > 0 { return "\(parts.days)d" }
        if parts.hours > 0 { return "\(parts.hours)h" }
        return "\(parts.minutes)m"
    }

    /// VoiceOver form of the same rounding: "2 hours and 5 minutes ago".
    static func spoken(from date: Date, to now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        guard let phrase = SpokenUsage.duration(seconds) else { return "just now" }
        return "\(phrase) ago"
    }

    private static func parts(from date: Date, to now: Date) -> (minutes: Int, hours: Int, days: Int)? {
        let seconds = now.timeIntervalSince(date)
        guard seconds.isFinite, seconds > 0, seconds < 1e12 else { return nil }
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        return (minutes, hours, days)
    }
}

enum WidgetLabelStyle: Equatable, Sendable {
    /// Caption 2. The normal Lock Screen caption.
    case caption
    /// 9 pt, only when the provider name itself does not fit at caption size.
    case tight
}

struct WidgetLabel: Equatable, Sendable {
    var text: String
    var style: WidgetLabelStyle
}

/// Lines for each widget family, longest first. The view shows the first line that fits
/// the slot, so a narrow phone keeps a shorter line and a wide phone keeps the detailed one.
enum WidgetCopy {
    static let last30Short = "30 Days"
    /// A bar at or under this share is the one the inline slot keeps when only one name fits.
    static let urgentFraction = 0.10

    static func inlineBarLines(bars: [WidgetBar], staleDate: Date?, now: Date) -> [String] {
        let shown = Array(bars.prefix(2))
        guard let first = shown.first else { return ["Cairn"] }
        let names = shown.map { (title: $0.title, providerName: $0.providerName) }
        let phrase = staleDate.map { WidgetAge.phrase(from: $0, to: now) }
        let short = staleDate.map { WidgetAge.short(from: $0, to: now) }
        let unit = staleDate.map { WidgetAge.unit(from: $0, to: now) }
        let primary = shown.first { $0.isEmptyTrack || $0.fraction <= urgentFraction } ?? first
        var lines: [String] = []
        if shown.count == 2 {
            lines.append(pair(shown, names: names, detailed: true, age: phrase))
            lines.append(pair(shown, names: names, detailed: false, age: short))
        }
        lines.append(single(primary, names: names, detailed: true, age: short))
        lines.append(single(primary, names: names, detailed: false, age: unit))
        lines.append(joining(value(primary), unit))
        return unique(lines)
    }

    static func inlineUsageLines(today: String, staleDate: Date?, now: Date) -> [String] {
        let phrase = staleDate.map { WidgetAge.phrase(from: $0, to: now) }
        let short = staleDate.map { WidgetAge.short(from: $0, to: now) }
        let unit = staleDate.map { WidgetAge.unit(from: $0, to: now) }
        return unique([
            joining("Cairn · Today \(today)", phrase),
            joining("Cairn · Today \(today)", short),
            joining("Today \(today)", short),
            joining(today, unit),
            today,
        ])
    }

    static func inlineNoticeLines(title: String, notice: WidgetNotice) -> [String] {
        unique([
            "\(title) · \(notice.text)",
            "\(title) · \(noticeMiddle(notice))",
            "\(title) · \(notice.shortLabel)",
        ])
    }

    static func circularBarLabels(
        title: String,
        providerName: String,
        among: [(title: String, providerName: String)],
        staleDate: Date?,
        now: Date
    ) -> [WidgetLabel] {
        let specific = BarName.shortName(
            title: title, providerName: providerName, among: among, alwaysProvider: true
        )
        let stem = BarName.stem(title: title)
        if let staleDate {
            let unit = WidgetAge.unit(from: staleDate, to: now)
            let age = WidgetAge.short(from: staleDate, to: now)
            return uniqueLabels([
                WidgetLabel(text: "\(providerName) · \(unit)", style: .caption),
                WidgetLabel(text: "\(providerName) · \(unit)", style: .tight),
                WidgetLabel(text: age, style: .caption),
            ])
        }
        return uniqueLabels([
            WidgetLabel(text: specific, style: .caption),
            WidgetLabel(text: providerName, style: .caption),
            WidgetLabel(text: providerName, style: .tight),
            WidgetLabel(text: stem, style: .caption),
        ])
    }

    /// Name, then a shorter name, for a row that keeps the percent at the trailing edge.
    static func barNames(
        title: String,
        providerName: String,
        among: [(title: String, providerName: String)]
    ) -> [String] {
        let specific = BarName.shortName(title: title, providerName: providerName, among: among)
        let stem = BarName.stem(title: title)
        var names = [specific]
        if providerName.count < specific.count { names.append(providerName) }
        if stem.count < specific.count { names.append(stem) }
        return unique(names)
    }

    static func barValue(_ bar: WidgetBar) -> String {
        bar.isEmptyTrack ? "Used Up" : UsageFormat.percent(bar.fraction)
    }

    private static func noticeMiddle(_ notice: WidgetNotice) -> String {
        switch notice {
        case .accountChanged: "Account Changed"
        case .waitingForMacs: "Waiting for Macs"
        case .unavailable: "Unavailable"
        case .signedOut, .restricted, .noRecentUsage, .updateApp, .unreachable, .allClear:
            notice.shortLabel
        }
    }

    private static func pair(
        _ bars: [WidgetBar],
        names: [(title: String, providerName: String)],
        detailed: Bool,
        age: String?
    ) -> String {
        let body = bars.map { "\(label($0, names: names, detailed: detailed)) \(value($0))" }.joined(separator: " · ")
        return joining(body, age)
    }

    private static func single(
        _ bar: WidgetBar,
        names: [(title: String, providerName: String)],
        detailed: Bool,
        age: String?
    ) -> String {
        let name = detailed
            ? BarName.shortName(
                title: bar.title, providerName: bar.providerName, among: names, alwaysProvider: true
            )
            : briefName(bar, names: names)
        return joining("\(name) \(value(bar))", age)
    }

    private static func label(
        _ bar: WidgetBar,
        names: [(title: String, providerName: String)],
        detailed: Bool
    ) -> String {
        if detailed {
            return BarName.shortName(
                title: bar.title, providerName: bar.providerName, among: names, alwaysProvider: false
            )
        }
        return briefName(bar, names: names)
    }

    /// Provider, or the metric stem when one provider has two metrics in the line.
    private static func briefName(
        _ bar: WidgetBar,
        names: [(title: String, providerName: String)]
    ) -> String {
        let stem = BarName.stem(title: bar.title)
        let sameProvider = names.filter {
            $0.providerName.caseInsensitiveCompare(bar.providerName) == .orderedSame
        }.count
        if sameProvider > 1 { return stem }
        return bar.providerName
    }

    private static func value(_ bar: WidgetBar) -> String { barValue(bar) }

    private static func joining(_ base: String, _ age: String?) -> String {
        guard let age, age != "now" else { return base }
        return "\(base) · \(age)"
    }

    private static func unique(_ lines: [String]) -> [String] {
        var seen: Set<String> = []
        return lines.filter { seen.insert($0).inserted }
    }

    private static func uniqueLabels(_ labels: [WidgetLabel]) -> [WidgetLabel] {
        var seen: Set<String> = []
        return labels.filter { label in
            let key = "\(label.style == .tight)|\(label.text)"
            return seen.insert(key).inserted
        }
    }
}
