import XCTest
@testable import Cairn

final class DurationCalendarEdgeTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTheCountdownIsElapsedTimeAcrossASpringForward() {
        let ny = calendar("America/New_York")
        let start = date(ny, 2026, 3, 7, 12)
        let end = date(ny, 2026, 3, 8, 12)
        XCTAssertEqual(end.timeIntervalSince(start), 23 * 3600, "the clocks skipped an hour")
        XCTAssertEqual(Formatters.duration(from: start, to: end, calendar: ny), "23h")
        XCTAssertEqual(Formatters.spokenDuration(from: start, to: end, calendar: ny), "23 hours")
    }

    func testTheCountdownIsElapsedTimeAcrossAFallBack() {
        let ny = calendar("America/New_York")
        let start = date(ny, 2026, 10, 31, 12)
        let end = date(ny, 2026, 11, 1, 12)
        XCTAssertEqual(end.timeIntervalSince(start), 25 * 3600)
        XCTAssertEqual(Formatters.duration(from: start, to: end, calendar: ny), "1d 1h")
        XCTAssertEqual(Formatters.spokenDuration(from: start, to: end, calendar: ny), "1 day and 1 hour")
    }

    func testAMonthRunsFromTheSameDayOfTheNextMonthWhateverItsLength() {
        let utc = calendar("UTC")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2027, 2, 1), to: date(utc, 2027, 3, 1), calendar: utc), "1mo", "28 days")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2028, 2, 1), to: date(utc, 2028, 3, 1), calendar: utc), "1mo", "29 days, leap year")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2026, 12, 31), to: date(utc, 2027, 1, 31), calendar: utc), "1mo", "over New Year")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2028, 2, 28), to: date(utc, 2028, 2, 29), calendar: utc), "1d", "a leap day")
    }

    func testYearsRollOverOnTheCalendarAnniversary() {
        let utc = calendar("UTC")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2026, 1, 1), to: date(utc, 2028, 1, 1), calendar: utc), "2y")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2028, 1, 1), to: date(utc, 2028, 12, 31), calendar: utc), "11mo 30d")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2027, 1, 1), to: date(utc, 2028, 1, 1), calendar: utc), "1y")
        XCTAssertEqual(Formatters.duration(from: date(utc, 2027, 1, 1), to: date(utc, 2029, 3, 1), calendar: utc), "2y 2mo")
    }

    func testRoundingUpToTheMinuteCanCrossAMonthBoundary() {
        let utc = calendar("UTC")
        let start = date(utc, 2027, 1, 1)
        let nextMonth = date(utc, 2027, 2, 1)
        XCTAssertEqual(Formatters.duration(from: start, to: nextMonth.addingTimeInterval(-30), calendar: utc), "1mo", "30 s short rounds up to the month")
        XCTAssertEqual(Formatters.duration(from: start, to: nextMonth.addingTimeInterval(-61), calendar: utc), "30d 23h", "a whole minute short stays under")
        XCTAssertEqual(Formatters.duration(from: start, to: nextMonth.addingTimeInterval(1), calendar: utc), "1mo", "a minute over is the third unit, which is never shown")
    }

    func testSpokenMonthsAndYearsAgreeInNumberAndJoin() {
        let utc = calendar("UTC")
        let start = date(utc, 2026, 11, 10, 9)
        let spoken = { (components: DateComponents) in
            Formatters.spokenDuration(from: start, to: utc.date(byAdding: components, to: start)!, calendar: utc)
        }
        XCTAssertEqual(spoken(DateComponents(month: 1)), "1 month")
        XCTAssertEqual(spoken(DateComponents(month: 1, day: 1)), "1 month and 1 day")
        XCTAssertEqual(spoken(DateComponents(month: 3, day: 17)), "3 months and 17 days")
        XCTAssertEqual(spoken(DateComponents(month: 12)), "1 year")
        XCTAssertEqual(spoken(DateComponents(month: 14)), "1 year and 2 months")
        XCTAssertEqual(spoken(DateComponents(year: 2, month: 1)), "2 years and 1 month")
        XCTAssertEqual(spoken(DateComponents(day: 1)), "1 day")
        XCTAssertEqual(spoken(DateComponents(minute: 1)), "1 minute")
    }

    func testTheSpokenAndShortFormsAreNilTogetherAndStayPlainASCII() {
        let utc = calendar("UTC")
        let start = date(utc, 2026, 11, 10, 9)
        for offset in [0.0, -1, -86_400 * 400, .nan, -.infinity] {
            let end = start.addingTimeInterval(offset)
            XCTAssertNil(Formatters.duration(from: start, to: end, calendar: utc), "\(offset)")
            XCTAssertNil(Formatters.spokenDuration(from: start, to: end, calendar: utc), "\(offset)")
        }
        let far = Formatters.duration(from: start, to: start.addingTimeInterval(1e300), calendar: utc) ?? ""
        let spokenFar = Formatters.spokenDuration(from: start, to: start.addingTimeInterval(1e300), calendar: utc) ?? ""
        XCTAssertTrue(far.contains("y"), far)
        XCTAssertTrue(spokenFar.contains(" years"), spokenFar)
        let long = Formatters.duration(from: start, to: date(utc, 2031, 12, 25), calendar: utc) ?? ""
        XCTAssertTrue(long.allSatisfy(\.isASCII), "digits stay Latin whatever the user's language")
    }
}
