import XCTest
@testable import CairnMobile

final class EmptyBarTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_762_704_000)

    func testASpentWeeklyAllowanceIsAnEmptyTrackAndDoesNotFadeTheIcon() {
        let track = MeterMath.weeklyTrack(
            title: "Weekly", periodMs: 7 * 86_400_000, used: 100, limit: 100, kind: "percent", showUsed: false
        )
        XCTAssertEqual(track, EmptyBar(fraction: 0, isEmptyTrack: true, fadesIcon: false))
    }

    func testASpentWeeklyAllowanceStaysEmptyUnderUsedAsWell() {
        let track = MeterMath.weeklyTrack(
            title: "Weekly quota", periodMs: nil, used: 100, limit: 100, kind: "percent", showUsed: true
        )
        XCTAssertEqual(track?.isEmptyTrack, true)
        XCTAssertEqual(track?.fraction, 0)
        XCTAssertEqual(track?.fadesIcon, false)
    }

    func testAPartlyUsedWeeklyAllowanceFillsAndKeepsTheIcon() {
        let left = MeterMath.weeklyTrack(
            title: "Session", periodMs: 7 * 86_400_000, used: 40, limit: 100, kind: "percent", showUsed: false
        )
        XCTAssertEqual(left?.isEmptyTrack, false)
        XCTAssertEqual(left?.fraction ?? -1, 0.6, accuracy: 0.0001)
        XCTAssertEqual(left?.fadesIcon, false)
    }

    func testALimitWithoutAWeeklyWindowHasNoHeadlineTrack() {
        let track = MeterMath.weeklyTrack(
            title: "Session", periodMs: 5 * 3_600_000, used: 100, limit: 100, kind: "percent", showUsed: false
        )
        XCTAssertNil(track)
    }

    func testPriorityDrawsEveryUsedUpLimitAsAnEmptyRing() {
        let spent = MeterMath.usedUpRing(fraction: 1, isUsedUp: true)
        let healthy = MeterMath.usedUpRing(fraction: 0.4, isUsedUp: false)
        XCTAssertEqual(spent, EmptyBar(fraction: 0, isEmptyTrack: true, fadesIcon: false))
        XCTAssertEqual(healthy.fraction, 0.4, accuracy: 0.0001)
        XCTAssertFalse(healthy.fadesIcon)
    }

    func testTheBoardKeepsAUsedUpWeeklyAsAnEmptyBarSlot() {
        let snapshot = snapshot(lines: [
            line(id: "weekly", title: "Weekly", used: 100, periodMs: 7 * 86_400_000),
            line(id: "session", title: "Session", used: 95, periodMs: 5 * 3_600_000),
        ])
        let board = PhoneModels.board(snapshot, now: now)
        XCTAssertEqual(board.usedUp.map(\.id), ["weekly"])
        XCTAssertEqual(board.usedUp.first?.track.isEmptyTrack, true)
        XCTAssertEqual(board.usedUp.first?.track.fraction, 0)
        XCTAssertEqual(board.usedUp.first?.track.fadesIcon, false)
        XCTAssertEqual(board.runningOut.map(\.id), ["session"])

        let cards = PhoneModels.cards(snapshot, now: now)
        XCTAssertEqual(cards.first?.weekly?.track.isEmptyTrack, true)
        XCTAssertNil(cards.first?.weekly?.percentText)
        XCTAssertEqual(cards.first?.meters.first { $0.id == "weekly" }?.isEmptyTrack, true)
        XCTAssertEqual(cards.first?.meters.first { $0.id == "weekly" }?.fraction, 0)

        let slots = PhoneModels.menuBarSlots(snapshot, now: now)
        XCTAssertTrue(slots.contains { $0.id == "weekly" && $0.isEmptyTrack && $0.fraction == 0 })
    }

    func testMenuBarsStopAtFive() {
        let lines = (0..<6).map { line(id: "w\($0)", title: "Weekly \($0)", used: 90 + Double($0), periodMs: 7 * 86_400_000) }
        let slots = PhoneModels.menuBarSlots(snapshot(lines: lines), now: now)
        XCTAssertEqual(slots.count, 5)
        XCTAssertEqual(BarGeometry.maxBars, 5)
        XCTAssertEqual(BarGeometry.capped(slots.map(\.fraction) + [0.1, 0.2]).count, 5)
    }

    func testZeroFractionDrawsNoFill() {
        XCTAssertEqual(BarGeometry.fill(trackW: 100, fraction: 0).fillW, 0)
        XCTAssertEqual(BarGeometry.fill(trackW: 100, fraction: -0.5).fillW, 0)
    }

    func testAFullBarFillsTheTrack() {
        let fill = BarGeometry.fill(trackW: 100, fraction: 1)
        XCTAssertEqual(fill.fillW, 100)
        XCTAssertEqual(fill.remainderW, 0)
        XCTAssertNil(fill.dividerX)
    }

    func testARowMeterUsesTheRawFraction() {
        let trackW: CGFloat = 426
        let row = BarGeometry.fill(trackW: trackW, fraction: 0.78, quantizeTail: false)
        XCTAssertEqual(row.fillW / trackW, 0.78, accuracy: 0.002)
        XCTAssertEqual(BarGeometry.visualFraction(0.78), 0.70, accuracy: 0.0001)
        let compact = BarGeometry.fill(trackW: trackW, fraction: 0.78, quantizeTail: true)
        XCTAssertEqual(compact.fillW / trackW, 0.70, accuracy: 0.01)
    }

    func testANearFullBarKeepsATail() {
        let fill = BarGeometry.fill(trackW: 100, fraction: 0.97)
        XCTAssertLessThan(fill.fillW, 100)
        XCTAssertGreaterThanOrEqual(fill.remainderW, 20)
        XCTAssertEqual(BarGeometry.visualFraction(0.97), 0.85, accuracy: 0.0001)
        XCTAssertEqual(BarGeometry.visualFraction(0.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(BarGeometry.visualFraction(.nan), 0)
    }

    private func snapshot(lines: [SnapshotDocument.Line]) -> SnapshotDocument {
        SnapshotDocument(
            schema: "cairn.snapshot.v1",
            deviceID: "mac-1",
            deviceName: "Studio",
            updatedAt: now,
            display: DisplaySettings(
                showUsageAs: "remaining", resetTimes: "relative", warning: 30, critical: 10,
                paceMarks: true, burningFast: true, useItOrLoseIt: true
            ),
            families: [
                SnapshotDocument.Family(
                    kind: "claude",
                    name: "Claude",
                    accounts: [
                        SnapshotDocument.Account(
                            id: "work", label: "Work", plan: "Max", refreshedAt: now,
                            problem: nil, isWaiting: false, lines: lines
                        )
                    ]
                )
            ]
        )
    }

    private func line(id: String, title: String, used: Double, periodMs: Int) -> SnapshotDocument.Line {
        SnapshotDocument.Line(
            id: id, title: title, kind: "percent", used: used, limit: 100,
            resetsAt: now.addingTimeInterval(3_600), periodDurationMs: periodMs,
            usedText: "\(Int(used))%", leftText: "\(Int(100 - used))%", figures: nil,
            sessionStart: nil, balance: nil, isPinned: false, isBurningFast: false
        )
    }
}
