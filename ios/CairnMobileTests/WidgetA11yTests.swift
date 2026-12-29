import WidgetKit
import XCTest
@testable import CairnMobile

final class WidgetA11yTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_783_888_800)

    func testUsageEntryAccessibilitySpokenLabelsAcrossFamilies() {
        let sample = UsageEntry.sample(now: now, mode: .cost)
        let today = UsageFormat.dollars(12.84)
        let yesterday = UsageFormat.dollars(24.10)
        let last30 = UsageFormat.dollars(412.06)

        // System Small
        let small = sample.accessibility(for: .systemSmall)
        XCTAssertTrue(small.hasPrefix("Cairn, Today \(today), Last 30 Days \(last30)"), small)

        // System Medium
        let medium = sample.accessibility(for: .systemMedium)
        XCTAssertTrue(medium.contains("Today \(today)"), medium)
        XCTAssertTrue(medium.contains("Yesterday \(yesterday)"), medium)
        XCTAssertTrue(medium.contains("Last 30 Days \(last30)"), medium)

        // Accessory Inline
        let inline = sample.accessibility(for: .accessoryInline)
        XCTAssertEqual(inline, "Cairn, Today \(today)")

        // Accessory Circular
        let circular = sample.accessibility(for: .accessoryCircular)
        XCTAssertEqual(circular, "Cairn, Today \(today)")

        // Accessory Rectangular
        let rectangular = sample.accessibility(for: .accessoryRectangular)
        XCTAssertEqual(rectangular, "Cairn, Today \(today), Last 30 Days \(last30)")
    }

    func testUsageEntryAccessibilityInTokenMode() {
        let sample = UsageEntry.sample(now: now, mode: .tokens)
        let today = UsageFormat.tokens(58_342)

        let small = sample.accessibility(for: .systemSmall)
        XCTAssertTrue(small.contains("Today \(today)"), small)
        XCTAssertTrue(small.contains("Last 30 Days 2.3M"), small)

        let inline = sample.accessibility(for: .accessoryInline)
        XCTAssertEqual(inline, "Cairn, Today \(today) tokens")
        XCTAssertTrue(small.contains("Last 30 Days 2.3M tokens"), small)
    }

    func testSpokenValuesNameTheirUnit() {
        XCTAssertEqual(WidgetFormat.spoken("58,342 tok", mode: .cost), "58,342 tokens")
        XCTAssertEqual(WidgetFormat.spoken("$12.84", mode: .cost), "$12.84")
        XCTAssertEqual(WidgetFormat.spoken("2.3M", mode: .tokens), "2.3M tokens")
        XCTAssertEqual(WidgetFormat.spoken(WidgetFormat.noData, mode: .tokens), WidgetFormat.noData)
    }

    func testUsageEntryAccessibilityRedactedNoticeAndStale() {
        let sample = UsageEntry.sample(now: now)

        // Redacted
        XCTAssertEqual(sample.accessibility(for: .systemSmall, isRedacted: true), WidgetPrivacy.hiddenLabel)
        XCTAssertEqual(sample.accessibility(for: .accessoryCircular, isRedacted: true), WidgetPrivacy.hiddenLabel)

        // Notice (no usage)
        var noticeEntry = sample
        noticeEntry.usage = nil
        noticeEntry.notice = .signedOut
        XCTAssertEqual(noticeEntry.accessibility(for: .systemSmall), "Cairn, Sign In to iCloud")
        XCTAssertEqual(noticeEntry.accessibility(for: .accessoryCircular), "Cairn, Sign In to iCloud")

        // Stale
        var staleEntry = sample
        staleEntry.stale = true
        let spokenStale = staleEntry.accessibility(for: .systemSmall, staleAge: "3 hours ago")
        XCTAssertTrue(spokenStale.contains("updated 3 hours ago"), spokenStale)

        // Partial
        var partialEntry = sample
        partialEntry.usage?.partial = true
        let spokenPartial = partialEntry.accessibility(for: .systemSmall)
        XCTAssertTrue(spokenPartial.contains("totals incomplete"), spokenPartial)
    }

    func testBarsEntryAccessibilityWithBarsAndNotice() {
        let sample = BarsEntry.sample(now: now)
        XCTAssertTrue(sample.accessibility.contains("Studio"), sample.accessibility)
        XCTAssertTrue(sample.accessibility.contains("Claude Weekly"), sample.accessibility)
        XCTAssertTrue(sample.accessibility.contains("Grok Weekly, used up"), sample.accessibility)

        let empty = BarsEntry(date: now, deviceName: nil, bars: [], notice: .allClear, stale: false)
        XCTAssertEqual(empty.accessibility, "Cairn, All Clear")

        let signedOut = BarsEntry(date: now, deviceName: nil, bars: [], notice: .signedOut, stale: false)
        XCTAssertEqual(signedOut.accessibility, "Cairn, Sign In to iCloud")
    }
}
