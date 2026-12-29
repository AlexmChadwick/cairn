import XCTest
@testable import Cairn

final class CompactDurationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func duration(_ seconds: TimeInterval) -> String? {
        Formatters.duration(from: start, to: start.addingTimeInterval(seconds))
    }

    func testNothingToCountReadsAsNil() {
        for seconds in [0.0, -10, -.infinity, .infinity, .nan] {
            XCTAssertNil(duration(seconds), "\(seconds) seconds")
        }
    }

    func testPartialMinutesRoundUpToAWholeMinute() {
        XCTAssertEqual(duration(1), "1m")
        XCTAssertEqual(duration(60), "1m")
        XCTAssertEqual(duration(61), "2m")
    }

    func testTheHourBoundaryDropsEmptyMinutes() {
        XCTAssertEqual(duration(59 * 60 + 1), "1h", "59 minutes and a second rounds up to the hour")
        XCTAssertEqual(duration(3_600), "1h")
        XCTAssertEqual(duration(3_601), "1h 1m")
        XCTAssertEqual(duration(7_200), "2h")
    }

    func testTheDayBoundaryDropsEmptyHours() {
        XCTAssertEqual(duration(86_400 - 1), "1d", "a second short of a day rounds up to the day")
        XCTAssertEqual(duration(86_400), "1d")
        XCTAssertEqual(duration(90_000), "1d 1h")
        XCTAssertEqual(duration(3 * 86_400), "3d")
    }

    func testSpokenDurationsSpellOutTheSameTwoUnits() {
        let spoken = { (seconds: TimeInterval) in Formatters.spokenDuration(from: self.start, to: self.start.addingTimeInterval(seconds)) }
        XCTAssertEqual(spoken(1), "1 minute")
        XCTAssertEqual(spoken(3_601), "1 hour and 1 minute")
        XCTAssertEqual(spoken(4 * 3_600 + 12 * 60), "4 hours and 12 minutes")
        XCTAssertEqual(spoken(3 * 86_400), "3 days")
        XCTAssertEqual(spoken(90_000), "1 day and 1 hour")
        XCTAssertNil(spoken(0))
        XCTAssertNil(spoken(.nan))
    }
}
