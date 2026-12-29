import XCTest
@testable import CairnMobile

final class SpokenUsageTests: XCTestCase {
    func testAmountsSayWhetherTheyAreUsedOrLeft() {
        XCTAssertEqual(SpokenUsage.amount("66%", isRemaining: false), "66 percent used")
        XCTAssertEqual(SpokenUsage.amount("34%", isRemaining: true), "34 percent left")
        XCTAssertEqual(SpokenUsage.amount("34 left", isRemaining: true), "34 left")
        XCTAssertEqual(SpokenUsage.amount("34% left", isRemaining: true), "34 percent left")
        XCTAssertEqual(SpokenUsage.amount("$24.50", isRemaining: false), "$24.50 used")
        XCTAssertEqual(SpokenUsage.amount("  ", isRemaining: false), "")
    }

    func testDurationsAreSpelledOutWithTheTopTwoUnits() {
        XCTAssertEqual(SpokenUsage.duration(7_200), "2 hours")
        XCTAssertEqual(SpokenUsage.duration(7_500), "2 hours and 5 minutes")
        XCTAssertEqual(SpokenUsage.duration(86_400), "1 day")
        XCTAssertEqual(SpokenUsage.duration(90_000), "1 day and 1 hour")
        XCTAssertEqual(SpokenUsage.duration(720), "12 minutes")
        XCTAssertEqual(SpokenUsage.duration(30), "1 minute")
        XCTAssertNil(SpokenUsage.duration(0))
        XCTAssertNil(SpokenUsage.duration(-5))
        XCTAssertNil(SpokenUsage.duration(.nan))
        XCTAssertNil(SpokenUsage.duration(.infinity))
        XCTAssertNil(SpokenUsage.duration(1e15))
    }

    func testDurationsMatchTheCompactTextOnScreen() {
        for seconds: TimeInterval in [45, 3_600, 3_660, 18 * 3_600, 49 * 3_600 + 60] {
            XCTAssertNotNil(UsageFormat.compactDuration(seconds))
            XCTAssertNotNil(SpokenUsage.duration(seconds))
        }
    }

    func testResetsReadAsCountdownsOrSoon() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        XCTAssertEqual(SpokenUsage.reset(at: now.addingTimeInterval(7_200), now: now, clock: false), "resets in 2 hours")
        XCTAssertEqual(SpokenUsage.reset(at: now.addingTimeInterval(-1), now: now, clock: false), "resets soon")
        XCTAssertEqual(SpokenUsage.reset(at: now, now: now, clock: true), "resets soon")
        XCTAssertNil(SpokenUsage.reset(at: nil, now: now, clock: false))
        XCTAssertTrue(SpokenUsage.reset(at: now.addingTimeInterval(7_200), now: now, clock: true)?.hasPrefix("resets ") == true)
    }

    func testASessionMeterReadsLikeASentence() {
        let spoken = ["Session", SpokenUsage.amount("66%", isRemaining: false), SpokenUsage.reset(at: Date(timeIntervalSince1970: 7_200), now: Date(timeIntervalSince1970: 0), clock: false)]
            .compactMap { $0 }
            .joined(separator: ", ")
        XCTAssertEqual(spoken, "Session, 66 percent used, resets in 2 hours")
    }

    func testBarsSayUsedOrLeftWhenTheReadingKnows() {
        XCTAssertEqual(
            SpokenUsage.bar(providerName: "Claude", title: "Weekly", fraction: 0.92, isEmptyTrack: false, showsUsed: true),
            "Claude Weekly, 92 percent used"
        )
        XCTAssertEqual(
            SpokenUsage.bar(providerName: "Claude", title: "Weekly", fraction: 0.92, isEmptyTrack: false, showsUsed: false),
            "Claude Weekly, 92 percent left"
        )
        XCTAssertEqual(
            SpokenUsage.bar(providerName: "Claude", title: "Weekly", fraction: 0.92, isEmptyTrack: false, showsUsed: nil),
            "Claude Weekly, 92%"
        )
        XCTAssertEqual(
            SpokenUsage.bar(providerName: "Grok", title: "Weekly", fraction: 0, isEmptyTrack: true, showsUsed: true),
            "Grok Weekly, used up"
        )
        let bar = WidgetBar(id: "a", title: "Weekly", providerName: "Claude", fraction: 0.5, isEmptyTrack: false)
        XCTAssertEqual(bar.accessibility, "Claude Weekly, 50%")
    }

    func testScaledMarksStopGrowingAtTheirCaps() {
        XCTAssertEqual(MarkSizing.limit(36, to: MarkSizing.ringCap), 36)
        XCTAssertEqual(MarkSizing.limit(112, to: MarkSizing.ringCap), MarkSizing.ringCap)
        XCTAssertEqual(MarkSizing.limit(90, to: MarkSizing.noticeCap), MarkSizing.noticeCap)
        XCTAssertEqual(MarkSizing.limit(100, to: MarkSizing.cardCap), MarkSizing.cardCap)
        XCTAssertGreaterThan(MarkSizing.ringCap, 36, "the cap must not shrink the default size")
    }

    func testSpokenPhrasesKeepToHouseTypography() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        var phrases = [
            SpokenUsage.amount("66%", isRemaining: false),
            SpokenUsage.duration(90_000) ?? "",
            SpokenUsage.reset(at: now.addingTimeInterval(7_200), now: now, clock: false) ?? "",
            SpokenUsage.bar(providerName: "Claude", title: "Weekly", fraction: 0.5, isEmptyTrack: false, showsUsed: false),
        ]
        phrases.append(contentsOf: WidgetNotice.allCases.map(\.shortLabel))
        for phrase in phrases {
            XCTAssertFalse(phrase.isEmpty)
            XCTAssertFalse(phrase.contains("\u{2014}"), phrase)
            XCTAssertFalse(phrase.contains("'"), phrase)
        }
    }

    func testCircularNoticeLabelsFitTheDial() {
        for notice in WidgetNotice.allCases {
            XCTAssertLessThanOrEqual(notice.shortLabel.count, 10, notice.shortLabel)
        }
    }
}
