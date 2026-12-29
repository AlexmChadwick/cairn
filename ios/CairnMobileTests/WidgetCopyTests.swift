import CoreGraphics
import XCTest
@testable import CairnMobile

/// Widths are SF Pro advances, slightly wide, so a line the test accepts still fits in the real font.
/// Budgets are the Human Interface Guidelines sizes for a 393×852 pt iPhone.
final class WidgetCopyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_783_888_800)

    func testChartDaysReadAsDatesNotIndexes() {
        XCTAssertTrue(UsageFormat.dayLabel("2026-07-12", timeZone: TimeZone(identifier: "UTC")!).contains("12"))
        XCTAssertEqual(UsageFormat.dayLabel("sample-3"), "sample-3")
    }

    func testCompactAgeUsesTheSameUnitsAsTheMac() {
        XCTAssertEqual(WidgetAge.phrase(from: now.addingTimeInterval(-3 * 3_600), to: now), "3h ago")
        XCTAssertEqual(WidgetAge.short(from: now.addingTimeInterval(-3 * 3_600), to: now), "3h ago")
        XCTAssertEqual(WidgetAge.unit(from: now.addingTimeInterval(-3 * 3_600), to: now), "3h")
        XCTAssertEqual(WidgetAge.phrase(from: now.addingTimeInterval(-(2 * 3_600 + 30 * 60)), to: now), "2h 30m ago")
        XCTAssertEqual(WidgetAge.short(from: now.addingTimeInterval(-(2 * 3_600 + 30 * 60)), to: now), "2h ago")
        XCTAssertEqual(WidgetAge.phrase(from: now.addingTimeInterval(-40 * 60), to: now), "40m ago")
        XCTAssertEqual(WidgetAge.phrase(from: now.addingTimeInterval(-(2 * 86_400 + 3 * 3_600)), to: now), "2d 3h ago")
        XCTAssertEqual(WidgetAge.short(from: now.addingTimeInterval(-(2 * 86_400 + 3 * 3_600)), to: now), "2d ago")
        XCTAssertEqual(WidgetAge.phrase(from: now.addingTimeInterval(60), to: now), "now")
        XCTAssertEqual(WidgetAge.spoken(from: now.addingTimeInterval(-3 * 3_600), to: now), "3 hours ago")
        XCTAssertEqual(WidgetAge.spoken(from: now.addingTimeInterval(-(2 * 3_600 + 5 * 60)), to: now), "2 hours and 5 minutes ago")
    }

    func testSingleUnitAgeRoundsUpAcrossEachBoundary() {
        func unit(_ seconds: TimeInterval) -> String { WidgetAge.unit(from: now.addingTimeInterval(-seconds), to: now) }
        XCTAssertEqual(unit(1), "1m", "a reading seconds old still shows a whole minute")
        XCTAssertEqual(unit(60), "1m")
        XCTAssertEqual(unit(61), "2m", "any part of a minute rounds up")
        XCTAssertEqual(unit(59 * 60 + 1), "1h", "59 minutes and a second rounds up into the hour")
        XCTAssertEqual(unit(3_601), "1h", "minutes past the hour are dropped in the single-unit form")
        XCTAssertEqual(unit(86_400 - 1), "1d", "a second short of a day rounds up into the day")
        XCTAssertEqual(unit(86_400 + 3_600), "1d")
    }

    func testAgeReadsNowForZeroFutureAndImplausibleGaps() {
        for seconds in [0.0, -5, -86_400, 2e12, .infinity] {
            let date = now.addingTimeInterval(-seconds)
            XCTAssertEqual(WidgetAge.unit(from: date, to: now), "now", "gap of \(seconds) seconds")
        }
        XCTAssertEqual(WidgetAge.short(from: now, to: now), "now", "short never appends ago to now")
    }

    func testInlineDropsTheSecondBarWhenTheNamesDoNotFit() {
        let lines = WidgetCopy.inlineBarLines(bars: [weekly("Claude", 0.92), weekly("ChatGPT", 0.64)], staleDate: nil, now: now)
        XCTAssertEqual(lines.first, "Claude Weekly 92% · ChatGPT Weekly 64%")
        XCTAssertGreaterThan(Self.width(lines[0], pointSize: 17), WidgetBudget.inline.width)
        XCTAssertEqual(Self.firstFit(lines, width: WidgetBudget.inline.width, pointSize: 17), "Claude 92% · ChatGPT 64%")
        XCTAssertLessThanOrEqual(Self.width("Claude 92% · ChatGPT 64%", pointSize: 17), WidgetBudget.inline.width)
    }

    func testInlineKeepsOneLongProviderWhenTwoNamesOverflow() {
        let lines = WidgetCopy.inlineBarLines(
            bars: [weekly("Antigravity", 1), weekly("OpenRouter", 0.88)], staleDate: nil, now: now
        )
        let chosen = Self.firstFit(lines, width: WidgetBudget.inline.width, pointSize: 17)
        XCTAssertEqual(chosen, "Antigravity Weekly 100%")
        XCTAssertFalse(chosen.contains("OpenRouter"))
        XCTAssertGreaterThan(Self.width(lines[0], pointSize: 17), WidgetBudget.inline.width)
        XCTAssertGreaterThan(Self.width(lines[1], pointSize: 17), WidgetBudget.inline.width)
    }

    func testInlineStaleAgeStaysOnTheLineThatFits() {
        let taken = now.addingTimeInterval(-3 * 3_600)
        let lines = WidgetCopy.inlineBarLines(
            bars: [weekly("Antigravity", 1), weekly("OpenRouter", 0.88)], staleDate: taken, now: now
        )
        XCTAssertEqual(
            Self.firstFit(lines, width: WidgetBudget.inline.width, pointSize: 17),
            "Antigravity 100% · 3h"
        )
        let crowded = WidgetCopy.inlineUsageLines(today: "999,999 tok", staleDate: taken, now: now)
        XCTAssertEqual(
            Self.firstFit(crowded, width: WidgetBudget.inline.width, pointSize: 17),
            "Today 999,999 tok · 3h ago"
        )
        XCTAssertGreaterThan(Self.width(crowded[0], pointSize: 17), WidgetBudget.inline.width)
        let fresh = WidgetCopy.inlineUsageLines(today: "999,999 tok", staleDate: nil, now: now)
        XCTAssertEqual(fresh.first, "Cairn · Today 999,999 tok")
        XCTAssertLessThanOrEqual(Self.width(fresh[0], pointSize: 17), WidgetBudget.inline.width)
    }

    func testInlineNoticesShortenTheLinesThatExceedTheSlot() {
        let changed = WidgetCopy.inlineNoticeLines(title: "Cairn", notice: .accountChanged)
        XCTAssertEqual(changed[0], "Cairn · iCloud Account Changed")
        XCTAssertGreaterThan(Self.width(changed[0], pointSize: 17), WidgetBudget.inline.width)
        XCTAssertEqual(Self.firstFit(changed, width: WidgetBudget.inline.width, pointSize: 17), "Cairn · Account Changed")

        let waiting = WidgetCopy.inlineNoticeLines(title: "Cairn", notice: .waitingForMacs)
        XCTAssertGreaterThan(Self.width(waiting[0], pointSize: 17), WidgetBudget.inline.width)
        XCTAssertEqual(Self.firstFit(waiting, width: WidgetBudget.inline.width, pointSize: 17), "Cairn · Waiting for Macs")

        let signIn = WidgetCopy.inlineNoticeLines(title: "Cairn", notice: .signedOut)
        XCTAssertEqual(Self.firstFit(signIn, width: WidgetBudget.inline.width, pointSize: 17), "Cairn · Sign In to iCloud")

        let offline = WidgetCopy.inlineNoticeLines(title: "Cairn", notice: .unreachable)
        XCTAssertEqual(offline.last, "Cairn · Offline")
        XCTAssertLessThanOrEqual(Self.width(offline.last ?? "", pointSize: 20), WidgetBudget.inline.width)
    }

    func testCircularStaleAgeFitsAndTheSystemPhrasesDoNot() {
        XCTAssertGreaterThan(Self.width("3 hours ago", pointSize: 11), WidgetBudget.circularCaptionWidth)
        XCTAssertGreaterThan(Self.width("59 min. ago", pointSize: 11), WidgetBudget.circularCaptionWidth)
        XCTAssertGreaterThan(Self.width("11 minutes ago", pointSize: 11), WidgetBudget.circularCaptionWidth)
        let age = WidgetAge.short(from: now.addingTimeInterval(-3 * 3_600), to: now)
        XCTAssertEqual(age, "3h ago")
        XCTAssertLessThanOrEqual(Self.width(age, pointSize: 11), WidgetBudget.circularCaptionWidth)
        XCTAssertLessThanOrEqual(Self.width("59m ago", pointSize: 11), WidgetBudget.circularCaptionWidth)
    }

    func testCircularLongProviderUsesTheTightLabel() {
        let labels = WidgetCopy.circularBarLabels(
            title: "Weekly", providerName: "Antigravity",
            among: [(title: "Weekly", providerName: "Antigravity")],
            staleDate: nil, now: now
        )
        XCTAssertEqual(labels.first?.text, "Antigravity Weekly")
        XCTAssertGreaterThan(Self.width("Antigravity Weekly", pointSize: 11), WidgetBudget.circularCaptionWidth)
        XCTAssertGreaterThan(Self.width("Antigravity", pointSize: 11), WidgetBudget.circularCaptionWidth)
        let chosen = Self.firstLabel(labels, width: WidgetBudget.circularCaptionWidth)
        XCTAssertEqual(chosen.text, "Antigravity")
        XCTAssertEqual(chosen.style, .tight)
        XCTAssertLessThanOrEqual(Self.width(chosen.text, pointSize: 9), WidgetBudget.circularCaptionWidth)

        let stale = WidgetCopy.circularBarLabels(
            title: "Weekly", providerName: "ChatGPT",
            among: [(title: "Weekly", providerName: "ChatGPT")],
            staleDate: now.addingTimeInterval(-3 * 3_600), now: now
        )
        let staleChoice = Self.firstLabel(stale, width: WidgetBudget.circularCaptionWidth)
        XCTAssertEqual(staleChoice.text, "3h ago")
        XCTAssertEqual(staleChoice.style, .caption)
    }

    func testCircularKeepsAShortProviderWithTheAge() {
        let labels = WidgetCopy.circularBarLabels(
            title: "Weekly", providerName: "Claude",
            among: [(title: "Weekly", providerName: "Claude")],
            staleDate: now.addingTimeInterval(-3 * 3_600), now: now
        )
        let chosen = Self.firstLabel(labels, width: WidgetBudget.circularCaptionWidth)
        XCTAssertEqual(chosen.text, "Claude · 3h")
        XCTAssertEqual(chosen.style, .tight)
    }

    func testBarRowShortensALongCollidingName() {
        let names = WidgetCopy.barNames(
            title: "Weekly", providerName: "Antigravity",
            among: [
                (title: "Weekly", providerName: "Antigravity"),
                (title: "Weekly", providerName: "Claude"),
            ]
        )
        XCTAssertEqual(names, ["Antigravity Weekly", "Antigravity", "Weekly"])
        let full = Self.width("Antigravity Weekly", pointSize: 11) + Self.width("100%", pointSize: 11) + 4
        let provider = Self.width("Antigravity", pointSize: 11) + Self.width("100%", pointSize: 11) + 4
        XCTAssertGreaterThan(full, WidgetBudget.rectangularBarTextWidth)
        XCTAssertLessThanOrEqual(provider, WidgetBudget.rectangularBarTextWidth)
        let usedUp = Self.width("Antigravity", pointSize: 11) + Self.width("Used Up", pointSize: 11) + 4
        XCTAssertLessThanOrEqual(usedUp, WidgetBudget.rectangularBarTextWidth)
    }

    func testLast30ShortensBesideALargeTokenCount() {
        let value = "999,999 tok"
        let full = Self.width(WidgetFormat.last30, pointSize: 11) + Self.width(value, pointSize: 12) + 4
        let short = Self.width(WidgetCopy.last30Short, pointSize: 11) + Self.width(value, pointSize: 12) + 4
        XCTAssertGreaterThan(full, WidgetBudget.smallContentWidth)
        XCTAssertLessThanOrEqual(short, WidgetBudget.smallContentWidth)
        XCTAssertEqual(WidgetCopy.last30Short, "30 Days")
        XCTAssertGreaterThan(Self.width(value, pointSize: 22), WidgetBudget.smallContentWidth)
        XCTAssertLessThanOrEqual(Self.width(value, pointSize: 20), WidgetBudget.smallContentWidth)
    }

    func testGeneratedLinesStayPlain() {
        let taken = now.addingTimeInterval(-3 * 3_600)
        var lines = WidgetCopy.inlineBarLines(
            bars: [weekly("Mistral", 0.4), weekly("Muse Code", 0)], staleDate: taken, now: now
        )
        lines += WidgetCopy.inlineUsageLines(today: "$12.84", staleDate: taken, now: now)
        lines += WidgetNotice.allCases.flatMap { WidgetCopy.inlineNoticeLines(title: "Cairn", notice: $0) }
        lines += WidgetCopy.circularBarLabels(
            title: "Vibe Plan", providerName: "Mistral",
            among: [(title: "Vibe Plan", providerName: "Mistral")],
            staleDate: taken, now: now
        ).map(\.text)
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}"), line)
            XCTAssertFalse(line.contains("\u{2013}"), line)
            XCTAssertFalse(line.contains("\u{2026}"), line)
            XCTAssertFalse(line.contains("hr."), line)
            XCTAssertFalse(line.contains("min."), line)
            XCTAssertFalse(line.contains("Beta"), line)
        }
    }

    private func weekly(_ provider: String, _ fraction: Double) -> WidgetBar {
        WidgetBar(
            id: provider, title: "Weekly", providerName: provider,
            fraction: fraction, isEmptyTrack: fraction == 0
        )
    }

    private static func firstFit(_ lines: [String], width: CGFloat, pointSize: CGFloat) -> String {
        lines.first { self.width($0, pointSize: pointSize) <= width } ?? lines[lines.count - 1]
    }

    private static func firstLabel(_ labels: [WidgetLabel], width: CGFloat) -> WidgetLabel {
        labels.first { label in
            let size: CGFloat = label.style == .caption ? 11 : 9
            return Self.width(label.text, pointSize: size) <= width
        } ?? labels[labels.count - 1]
    }

    private static func width(_ text: String, pointSize: CGFloat) -> CGFloat {
        text.reduce(0) { $0 + advance($1) * pointSize }
    }

    private static func advance(_ character: Character) -> CGFloat {
        switch character {
        case "i", "l", "j", "I", "’", "'", ".": return 0.28
        case "t", "f", "r": return 0.40
        case " ": return 0.28
        case "m", "w", "M", "W": return 0.90
        case "%": return 1.00
        case "·": return 0.40
        case ",", ":": return 0.32
        case "$": return 0.62
        case "0"..."9": return 0.62
        case "A"..."Z": return 0.72
        default: return 0.58
        }
    }
}
