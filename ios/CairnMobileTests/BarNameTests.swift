import XCTest
@testable import CairnMobile

final class BarNameTests: XCTestCase {
    func testCollidingWeeklyNamesIncludeTheProvider() {
        let among = [
            (title: "Weekly", providerName: "Claude"),
            (title: "Weekly", providerName: "ChatGPT"),
            (title: "Fast Requests", providerName: "Cursor"),
            (title: "Session", providerName: "ChatGPT"),
        ]
        XCTAssertEqual(BarName.shortName(title: "Weekly", providerName: "Claude", among: among), "Claude Weekly")
        XCTAssertEqual(BarName.shortName(title: "Weekly", providerName: "ChatGPT", among: among), "ChatGPT Weekly")
        XCTAssertEqual(BarName.shortName(title: "Fast Requests", providerName: "Cursor", among: among), "Fast")
        XCTAssertEqual(BarName.shortName(title: "Session", providerName: "ChatGPT", among: among), "Session")
    }

    func testCircularNamesAlwaysIncludeTheProvider() {
        let among = [
            (title: "Weekly", providerName: "Claude"),
            (title: "Fast Requests", providerName: "Cursor"),
        ]
        XCTAssertEqual(
            BarName.shortName(title: "Weekly", providerName: "Claude", among: among, alwaysProvider: true),
            "Claude Weekly"
        )
        XCTAssertEqual(
            BarName.shortName(title: "Fast Requests", providerName: "Cursor", among: among, alwaysProvider: true),
            "Cursor Fast"
        )
    }

    func testStemAlreadyContainingTheProviderIsLeftAlone() {
        let among = [(title: "Claude Weekly", providerName: "Claude")]
        XCTAssertEqual(
            BarName.shortName(title: "Claude Weekly", providerName: "Claude", among: among, alwaysProvider: true),
            "Claude"
        )
    }
}
