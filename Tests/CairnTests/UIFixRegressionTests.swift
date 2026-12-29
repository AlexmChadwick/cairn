import AppKit
import XCTest
@testable import Cairn

@MainActor
final class UIFixRegressionTests: XCTestCase {
    func testOnlyTheWarningBadgeUsesDarkText() {
        XCTAssertTrue(Theme.badgeTextIsDark(.warning))
        XCTAssertFalse(Theme.badgeTextIsDark(.normal))
        XCTAssertFalse(Theme.badgeTextIsDark(.critical))
    }

    func testTokenMixShadesStayVisibleAndFadeInOrder() {
        let shades = TokenMix.shades
        XCTAssertEqual(shades.first, 1)
        XCTAssertGreaterThanOrEqual(shades.min() ?? 0, 0.35)
        XCTAssertEqual(shades, shades.sorted(by: >))
    }

    func testPlanFontMatchesTheSwiftUIPlanFont() {
        XCTAssertEqual(DashboardGrid.planNSFont.pointSize, 10)
    }
}
