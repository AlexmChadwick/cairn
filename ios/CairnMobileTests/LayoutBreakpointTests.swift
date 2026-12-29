import XCTest
@testable import CairnMobile

final class LayoutBreakpointTests: XCTestCase {
    func testCompactWidthStaysOneColumn() {
        let signal = LayoutSignal(
            horizontalSizeClass: .compact, width: 466, height: 678,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .compact)
    }

    func testAWideCompactSceneDoesNotBecomeTwoColumns() {
        let signal = LayoutSignal(
            horizontalSizeClass: .compact, width: 800, height: 500,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .compact)
    }

    func testRegularFlatIsTwoColumns() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 669, height: 951,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .regular)
    }

    func testANarrowRegularSceneFallsBackToOneColumn() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 420, height: 700,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .compact)
    }

    func testAnUnmeasuredRegularSceneDoesNotFlashToCompact() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 0, height: 0,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .regular)
    }

    func testAVerticalDivisionIsABook() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 669, height: 951,
            activeDivisionWidth: 40, activeDivisionHeight: 900, divisionPresent: true
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .book)
    }

    func testAHorizontalDivisionOnARegularSceneIsTabletop() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 951, height: 669,
            activeDivisionWidth: 900, activeDivisionHeight: 40, divisionPresent: true
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .tabletop)
    }

    func testAHorizontalDivisionOnACompactSceneStaysABook() {
        let signal = LayoutSignal(
            horizontalSizeClass: .compact, width: 466, height: 678,
            activeDivisionWidth: 400, activeDivisionHeight: 40, divisionPresent: true
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .book)
    }

    func testAnInactiveDivisionDoesNotChangeTheLayout() {
        let signal = LayoutSignal(
            horizontalSizeClass: .regular, width: 669, height: 951,
            activeDivisionWidth: 0, activeDivisionHeight: 0, divisionPresent: true
        )
        XCTAssertEqual(LayoutBreakpoint.layout(signal), .regular)
    }

    func testADivisionPrefersAnEvenColumnCount() {
        XCTAssertEqual(LayoutBreakpoint.columnCount(width: 168 * 3, divisionPresent: true), 2)
        XCTAssertEqual(LayoutBreakpoint.columnCount(width: 168 * 4, divisionPresent: true), 4)
        XCTAssertEqual(LayoutBreakpoint.columnCount(width: 168 * 3, divisionPresent: false), 3)
        XCTAssertEqual(LayoutBreakpoint.columnCount(width: 100, divisionPresent: true), 1)
    }

    func testSelectionSurvivesAFoldAndFallsBackWhenTheMacIsGone() {
        XCTAssertEqual(LayoutBreakpoint.resolvedSelection("studio", in: ["studio", "laptop"]), "studio")
        XCTAssertEqual(LayoutBreakpoint.resolvedSelection("missing", in: ["studio"]), "studio")
        XCTAssertNil(LayoutBreakpoint.resolvedSelection(nil, in: []))
    }

    func testRegularWidthBreakpointThreshold() {
        let justBelow = LayoutSignal(
            horizontalSizeClass: .regular, width: LayoutBreakpoint.minimumPane * 2 - 1, height: 700,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(justBelow), .compact)

        let exactlyAt = LayoutSignal(
            horizontalSizeClass: .regular, width: LayoutBreakpoint.minimumPane * 2, height: 700,
            activeDivisionWidth: nil, activeDivisionHeight: nil, divisionPresent: false
        )
        XCTAssertEqual(LayoutBreakpoint.layout(exactlyAt), .regular)
    }

    func testArrangementAxesForCompactAndSplitLayouts() {
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .compact), .horizontal)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .regular), .horizontal)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .book), .horizontal)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .tabletop), .vertical)
    }
}
