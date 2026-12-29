import XCTest
@testable import Cairn

final class PriorityGaugeTests: XCTestCase {
    func testGaugeDrawsNoArcAtZero() {
        XCTAssertFalse(PriorityGauge.drawsArc(for: 0))
        XCTAssertFalse(PriorityGauge.drawsArc(for: -0.2))
        XCTAssertTrue(PriorityGauge.drawsArc(for: 0.01))
        XCTAssertTrue(PriorityGauge.drawsArc(for: 1))
    }
}
