import Foundation

struct MenuBarContent: Equatable {
    struct Item: Equatable, Identifiable {
        let id: String
        let provider: Provider
        let label: String
        let shortLabel: String
        let value: String
        /// How full its bar draws in the Bars style, or nil for a limit with no bound, which has no bar.
        /// A used-up limit is 0, an empty track.
        var barFraction: Double?
        /// The value is a bounded used or left reading, so VoiceOver can say which. The menu bar
        /// itself stays the short form ("96%").
        var speaksReading = false
        var speaksRemaining = false

        var accessibilityPhrase: String {
            MenuBarSpeech.phrase(
                provider: provider.fullName, label: label, value: value,
                speaksReading: speaksReading, speaksRemaining: speaksRemaining
            )
        }
    }

    static let maxBars = 5

    let items: [Item]
    var overflow = 0
    var updateAvailable = false
    var style: MenuBarStyle = .text

    var isEmpty: Bool { items.isEmpty }

    /// The Bars style's bars, top to bottom: the shown limits that have a bound, at most five.
    var bars: [Double] { Array(items.compactMap(\.barFraction).prefix(Self.maxBars)) }

    var accessibilityText: String {
        let shown = items.map(\.accessibilityPhrase)
        let more = overflow > 0 ? ["\(overflow) more"] : []
        let update = updateAvailable ? ["Update available"] : []
        return (shown + more + update).joined(separator: "; ")
    }
}

/// What VoiceOver reads for a menu bar limit. The icon keeps the compact value.
enum MenuBarSpeech {
    /// "96%" becomes "96 percent used" or "96 percent left". A value that already says used, left,
    /// or remaining only expands the percent sign.
    static func reading(_ value: String, remaining: Bool) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        let expanded = trimmed.replacingOccurrences(of: "%", with: " percent")
        let lower = trimmed.lowercased()
        if lower.contains("left") || lower.contains("used") || lower.contains("remaining") {
            return expanded
        }
        if lower == WidgetData.noDataValue.lowercased() { return expanded }
        return expanded + (remaining ? " left" : " used")
    }

    /// A meter says used or left. A balance or other figure keeps its own words, with only a percent
    /// sign expanded.
    static func amountLabel(_ text: String, isMeter: Bool, remaining: Bool) -> String {
        guard isMeter else { return text.replacingOccurrences(of: "%", with: " percent") }
        return reading(text, remaining: remaining)
    }

    static func phrase(
        provider: String, label: String, value: String, speaksReading: Bool, speaksRemaining: Bool
    ) -> String {
        let spoken = speaksReading
            ? reading(value, remaining: speaksRemaining)
            : value.replacingOccurrences(of: "%", with: " percent")
        return "\(provider), \(label), \(spoken)"
    }
}

@MainActor
enum MenuBarContentBuilder {
    private static let genericWords: Set<String> = ["models", "bot", "usage"]

    /// Only what's running out, or with `alwaysShows` every section of the Priority tab in its order, top to bottom.
    /// The Bars style picks the same limits but draws them in the dashboard's provider order, so the bars read
    /// top to bottom as the popover lists its providers. It always lists every section, whatever `alwaysShows`
    /// says, and a limit with no bound never takes one of its slots, so a pinned balance cannot crowd out the bars.
    static func build(board: PriorityBoard, limit: MenuBarLimit, alwaysShows: Bool = false, style: MenuBarStyle = .text) -> MenuBarContent {
        guard limit != .iconOnly else { return MenuBarContent(items: [], style: style) }
        let alwaysShows = alwaysShows || style == .bars
        let pinned = board.pinned.map { ($0.provider, $0.line, $0.data.isBounded ? $0.data.fraction : nil) }
        let listed = { (items: [PriorityItem]) in items.map { ($0.provider, $0.line, $0.data.isBounded ? $0.barFraction : nil) } }
        var counted = alwaysShows ? pinned + listed(board.attention + board.useItOrLoseIt) : listed(board.attention)
        var usedUp = alwaysShows ? listed(board.usedUp) : []
        if style == .bars {
            counted = counted.filter { $0.2 != nil }
            usedUp = usedUp.filter { $0.2 != nil }
        }
        let picked = Array((counted + usedUp).prefix(limit.count))
        let ordered = style == .bars
            ? picked.enumerated().sorted { lhs, rhs in
                (board.dashboardOrder[lhs.element.1.id] ?? .max, lhs.offset) < (board.dashboardOrder[rhs.element.1.id] ?? .max, rhs.offset)
            }.map(\.element)
            : picked
        let shown = ordered.map { provider, line, barFraction in
            let label = line.data.title
            return MenuBarContent.Item(
                id: line.id,
                provider: provider,
                label: label,
                shortLabel: shortLabel(label),
                value: line.data.menuBarValue,
                barFraction: barFraction,
                speaksReading: line.data.hasMeterStyleToggle,
                speaksRemaining: line.data.displayMode == .remaining
            )
        }
        return MenuBarContent(items: shown, overflow: max(0, counted.count - shown.count), style: style)
    }

    static func shortLabel(_ label: String) -> String {
        var words = label.split(separator: " ")
        guard words.count > 1, let last = words.last, genericWords.contains(last.lowercased()) else { return label }
        words.removeLast()
        return words.joined(separator: " ")
    }
}
