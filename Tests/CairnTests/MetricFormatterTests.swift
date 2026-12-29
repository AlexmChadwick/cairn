import XCTest
@testable import Cairn

final class MetricFormatterTests: XCTestCase {
    func testDollarsAbbreviateAboveAThousandPerStyle() {
        XCTAssertEqual(MetricFormatter.number(0, kind: .dollars, style: .tray), "$0")
        XCTAssertEqual(MetricFormatter.number(0.25, kind: .dollars, style: .tray), "$0.25")
        XCTAssertEqual(MetricFormatter.number(129.81, kind: .dollars, style: .tray), "$130")
        XCTAssertEqual(MetricFormatter.number(2059.07, kind: .dollars, style: .tray), "$2.1K")
        XCTAssertEqual(MetricFormatter.number(40.76, kind: .dollars, style: .row), "$40.76")
        XCTAssertEqual(MetricFormatter.number(2059.07, kind: .dollars, style: .row), "$2.1K")
    }

    func testCountsAbbreviateInTrayAndRow() {
        XCTAssertEqual(MetricFormatter.number(56_904_995, kind: .count, style: .tray), "56.9M")
        XCTAssertEqual(MetricFormatter.number(56_904_995, kind: .count, style: .row), "56.9M")
        XCTAssertEqual(MetricFormatter.number(1_485_201_513, kind: .count, style: .row), "1.5B")
        XCTAssertEqual(MetricFormatter.number(820.6, kind: .count, style: .row), "820.6")
    }

    func testCountsKeepOneDecimalUnlessAskedForTwo() {
        XCTAssertEqual(MetricFormatter.number(4.15, kind: .count, style: .row), "4.2", "other providers keep one decimal")
        XCTAssertEqual(MetricFormatter.number(4.15, kind: .count, style: .row, countFractionDigits: 2), "4.15")
        XCTAssertEqual(MetricFormatter.number(4, kind: .count, style: .row, countFractionDigits: 2), "4", "no trailing zeros")
        XCTAssertEqual(MetricFormatter.number(12.5, kind: .count, style: .tray, countFractionDigits: 2), "12.5")
        XCTAssertEqual(MetricFormatter.number(999.99, kind: .count, style: .row, countFractionDigits: 2), "999.99")
        XCTAssertEqual(MetricFormatter.number(1000, kind: .count, style: .row, countFractionDigits: 2), "1K", "large values stay compact")
        XCTAssertEqual(MetricFormatter.number(56_904_995, kind: .count, style: .row, countFractionDigits: 2), "56.9M")
    }

    @MainActor
    func testKiroCreditsShowTwoDecimals() throws {
        let descriptor = try XCTUnwrap(
            AccountProviderRuntime.widgetDescriptors(for: Account(kind: .kiro, label: "Kiro")).first { $0.key == "credits" }
        )
        var data = WidgetData(title: "Credits", kind: .count, used: 4.15, limit: 1000)
        data.countFractionDigits = descriptor.sample.countFractionDigits
        XCTAssertEqual(descriptor.sample.countFractionDigits, 2)
        XCTAssertEqual(data.valueText, "4.15")
    }

    func testKiroCreditsThatRoundUpToAThousandReadAsCompact() {
        XCTAssertEqual(MetricFormatter.number(999.99, kind: .count, style: .row, countFractionDigits: 2), "999.99")
        XCTAssertEqual(MetricFormatter.number(999.996, kind: .count, style: .row, countFractionDigits: 2), "1K")
        XCTAssertEqual(MetricFormatter.number(1000, kind: .count, style: .row, countFractionDigits: 2), "1K")
        XCTAssertEqual(MetricFormatter.number(999.96, kind: .count, style: .row), "1,000", "other providers keep their rounding")
    }

    func testPercentRoundsToWholeInEveryStyle() {
        XCTAssertEqual(MetricFormatter.number(95, kind: .percent, style: .row), "95%")
        XCTAssertEqual(MetricFormatter.number(95.4, kind: .percent, style: .tray), "95%")
    }

    func testPercentClampsOutOfRangeSamples() {
        XCTAssertEqual(MetricFormatter.number(-5, kind: .percent, style: .row), "0%")
        XCTAssertEqual(MetricFormatter.number(130, kind: .percent, style: .tray), "100%")
    }

    func testValueStringAppendsUnitLabelWhenPresent() {
        let credits = MetricValue(number: 772, kind: .count, label: "credits")
        XCTAssertEqual(MetricFormatter.string(for: credits, style: .row), "772 credits")
        let tokens = MetricValue(number: 56_904_995, kind: .count)
        XCTAssertEqual(MetricFormatter.string(for: tokens, style: .tray), "56.9M")
    }
}
