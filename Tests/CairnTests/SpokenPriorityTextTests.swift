import XCTest
@testable import Cairn

@MainActor
final class SpokenPriorityTextTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3600
    private let day: TimeInterval = 24 * 3600
    private var week: TimeInterval { 7 * day }

    private let personal = Provider(id: "claude@1", kind: .claude, accountLabel: "Personal")

    private func paced(_ title: String, used: Double, elapsed: Double, period: TimeInterval? = nil) -> WidgetData {
        let period = period ?? week
        var data = WidgetData(title: title, kind: .percent, used: used, limit: 100)
        data.resetsAt = now.addingTimeInterval((1 - elapsed) * period)
        data.periodDurationMs = Int(period * 1000)
        return data
    }

    private func account(_ lines: WidgetData...) -> DashboardAccount {
        DashboardAccount(provider: personal, lines: lines.map { data in
            DashboardLine(
                descriptor: WidgetDescriptor(provider: personal, key: data.title, metricLabel: data.title, sample: data),
                data: data
            )
        })
    }

    func testABurningFastLimitSpeaksWhenItRunsOutInTheWordsItWritesIt() {
        let board = PriorityBoard.make(
            accounts: [account(
                paced("Session", used: 27, elapsed: 25 * 60 / (5 * hour), period: 5 * hour),
                paced("Weekly", used: 9, elapsed: 6 * hour / week)
            )],
            burningFast: BurningFast(), now: now
        )
        XCTAssertEqual(board.attention.map { $0.runOutText(now: now) }, ["Out in 1h 8m", "Out in 2d 12h"])
        XCTAssertEqual(board.attention.map { $0.spokenRunOutText(now: now) }, ["runs out in 1 hour and 8 minutes", "runs out in 2 days and 12 hours"])
    }

    func testALowLimitNotBurningFastHasNoRunOutReading() {
        let board = PriorityBoard.make(accounts: [account(paced("Weekly", used: 80, elapsed: 0.9))], now: now)
        XCTAssertEqual(board.attention.count, 1)
        XCTAssertNil(board.attention[0].runOutText(now: now))
        XCTAssertNil(board.attention[0].spokenRunOutText(now: now))
        XCTAssertNil(board.attention[0].spokenResetsInText(now: now))
    }

    func testAUseItOrLoseItLimitSpeaksItsResetAndRoundsUpToTheMinute() {
        var limit = paced("Weekly", used: 20, elapsed: 1)
        limit.resetsAt = now.addingTimeInterval(6 * hour - 1)
        let board = PriorityBoard.make(accounts: [account(limit)], burningFast: BurningFast(), useItOrLoseIt: true, now: now)
        let item = board.useItOrLoseIt[0]
        XCTAssertEqual(item.resetsInText(now: now), "Resets in 6h")
        XCTAssertEqual(item.spokenResetsInText(now: now), "resets in 6 hours")
        XCTAssertNil(item.spokenRunOutText(now: now))
        XCTAssertNil(item.runOutText(now: now))
    }

    func testAUsedUpLimitSpeaksItsResetAndAPastDueOneSaysSoon() {
        var limit = paced("Weekly", used: 100, elapsed: 0.5)
        limit.resetsAt = now.addingTimeInterval(22 * hour + 10 * 60)
        var item = PriorityBoard.make(accounts: [account(limit)], now: now).usedUp[0]
        XCTAssertEqual(item.usedUpNote(now: now), "22h 10m")
        XCTAssertEqual(item.usedUpSpokenNote(now: now), "resets in 22 hours and 10 minutes")

        limit.resetsAt = now.addingTimeInterval(-1)
        item = PriorityBoard.make(accounts: [account(limit)], now: now).usedUp[0]
        XCTAssertEqual(item.usedUpNote(now: now), "soon")
        XCTAssertEqual(item.usedUpSpokenNote(now: now), "resets soon")
    }

    func testAnEmptyBalanceSpeaksNoNoteAndAUsedUpLimitWithoutAResetHasNone() {
        let balance = WidgetData(title: "Credits", kind: .dollars, used: 100, limit: 100)
        let item = PriorityBoard.make(accounts: [account(balance)], now: now).usedUp.first
        XCTAssertNotNil(item)
        XCTAssertNil(item?.usedUpSpokenNote(now: now))

        var limit = paced("Weekly", used: 100, elapsed: 0.5)
        limit.resetsAt = nil
        let noReset = PriorityBoard.make(accounts: [account(limit)], now: now).usedUp.first
        XCTAssertNil(noReset?.usedUpSpokenNote(now: now))
        XCTAssertNil(noReset?.usedUpNote(now: now))
    }

    func testAbsoluteResetsReadAsADayAndTimeForVoiceOver() {
        let calendar = Calendar.current
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        func spoken(afterHours hours: Double) -> String? {
            var data = WidgetData(title: "Weekly", kind: .percent, used: 10, limit: 100)
            data.resetDisplayMode = .absolute
            data.resetsAt = noon.addingTimeInterval(hours * hour)
            return data.spokenResetText(now: noon, calendar: calendar)
        }
        let time = { (hours: Double) in TimeFormatSetting.current.shortTime(noon.addingTimeInterval(hours * self.hour)) }
        XCTAssertEqual(spoken(afterHours: 1), "resets today at \(time(1))")
        XCTAssertEqual(spoken(afterHours: 36)?.hasPrefix("resets "), true)
        XCTAssertEqual(spoken(afterHours: 36)?.hasSuffix(" at \(time(36))"), true)
        XCTAssertEqual(spoken(afterHours: 36)?.contains(" on "), false, "within a week it names the weekday")
        XCTAssertEqual(spoken(afterHours: 24 * 9 + 1), "resets on \(Formatters.monthDayLabel(noon.addingTimeInterval((24 * 9 + 1) * hour)))")
        XCTAssertEqual(spoken(afterHours: -1), "resets soon", "a past reset says soon, as the row does")
    }
}
