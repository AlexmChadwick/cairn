import XCTest
@testable import Cairn

final class ParserRangeEdgeTests: XCTestCase {
    func testEpochDateIncludesBothEndsOfTheTwoThousandToTwoTwoHundredRange() {
        XCTAssertEqual(ProviderParse.date(epochSeconds: 946_684_800), Date(timeIntervalSince1970: 946_684_800), "2000-01-01 UTC")
        XCTAssertEqual(ProviderParse.date(epochSeconds: 7_258_118_400), Date(timeIntervalSince1970: 7_258_118_400), "2200-01-01 UTC")
        XCTAssertNil(ProviderParse.date(epochSeconds: 946_684_799.9))
        XCTAssertNil(ProviderParse.date(epochSeconds: 7_258_118_400.1))
    }

    func testEpochMillisecondsAreNotMistakenForSeconds() {
        XCTAssertNil(ProviderParse.date(epochSeconds: 1_793_750_400_000), "a millisecond stamp lands past 2200")
    }

    func testBoundedKeepsTheRangeEdgesAndDropsJustOutside() {
        XCTAssertNotNil(ProviderParse.bounded(Date(timeIntervalSince1970: 946_684_800)))
        XCTAssertNotNil(ProviderParse.bounded(Date(timeIntervalSince1970: 7_258_118_400)))
        XCTAssertNil(ProviderParse.bounded(Date(timeIntervalSince1970: 7_258_118_401)))
        XCTAssertNil(ProviderParse.bounded(.distantPast))
        XCTAssertNil(ProviderParse.bounded(.distantFuture))
    }

    func testNumberTrimsWhitespaceAndRejectsNonDecimalSpellings() {
        XCTAssertEqual(ProviderParse.number(" 42\n"), 42)
        XCTAssertEqual(ProviderParse.number("+5"), 5)
        XCTAssertEqual(ProviderParse.number(".5"), 0.5)
        XCTAssertNil(ProviderParse.number(""))
        XCTAssertNil(ProviderParse.number("   "))
        XCTAssertNil(ProviderParse.number("1,5"))
        XCTAssertNil(ProviderParse.number("1_000"))
        XCTAssertNil(ProviderParse.number("1e999"), "overflows to infinity")
        XCTAssertNil(ProviderParse.number("-1e999"))
        XCTAssertNil(ProviderParse.number("0x1P-2"))
        XCTAssertNil(ProviderParse.number("-0xA"))
        XCTAssertNil(ProviderParse.number(NSNull()))
        XCTAssertNil(ProviderParse.number(nil))
        XCTAssertNil(ProviderParse.number(["1"]))
    }

    func testIntReturnsNilInsteadOfTrappingOutsideTheRange() {
        XCTAssertEqual(ProviderParse.int(1.9), 1)
        XCTAssertEqual(ProviderParse.int(-1.9), -1)
        XCTAssertEqual(ProviderParse.int(0), 0)
        XCTAssertNotNil(ProviderParse.int(9.2e18))
        XCTAssertNil(ProviderParse.int(9_223_372_036_854_775_808))
        XCTAssertNil(ProviderParse.int(-1e19))
        XCTAssertNil(ProviderParse.int(.nan))
        XCTAssertNil(ProviderParse.int(.infinity))
        XCTAssertNil(ProviderParse.int(-.infinity))
    }
}
