import XCTest
@testable import Cairn

final class AntigravityQuotaFractionTests: XCTestCase {
    private func summary(session fraction: String) -> Data {
        Data("""
        {"groups":[
          {"displayName":"Gemini Models","buckets":[
            {"bucketId":"gemini-5h","remainingFraction":\(fraction)},
            {"bucketId":"gemini-weekly","remainingFraction":0.7}
          ]},
          {"displayName":"Claude and GPT models","buckets":[
            {"bucketId":"3p-5h","remainingFraction":0.6},
            {"bucketId":"3p-weekly","remainingFraction":0.5}
          ]}
        ]}
        """.utf8)
    }

    private func used(_ lines: [MetricLine]?, _ label: String) -> Double? {
        for case .progress(label, let used, _, _, _, _) in lines ?? [] { return used }
        return nil
    }

    /// 0 and 1 are the edges of a share; both are real values and show as fully used and unused.
    func testTheEdgesOfAShareAreKept() {
        XCTAssertEqual(used(AntigravityUsageMapper.parseQuotaSummaries([summary(session: "0")]), "Session"), 100)
        XCTAssertEqual(used(AntigravityUsageMapper.parseQuotaSummaries([summary(session: "1")]), "Session"), 0)
        XCTAssertEqual(used(AntigravityUsageMapper.parseQuotaSummaries([summary(session: "0.25")]), "Session"), 75)
    }

    /// Before the fix 5 was clamped to a full allowance (0% used) and -5 to a spent one (100% used), so
    /// each of these kept a Session row. Now the row is left off while the other pools stay.
    func testAFractionThatIsNotAShareDropsOnlyItsRow() {
        for fraction in ["5", "1.5", "1.01", "100", "-1.5", "-5", "-1000000", "1e308", "-1e308"] {
            let lines = AntigravityUsageMapper.parseQuotaSummaries([summary(session: fraction)])
            XCTAssertEqual(lines?.map(\.label), ["Weekly", "Claude", "Claude Weekly"], fraction)
        }
    }

    /// A small negative or a rounding hair above 1 is noise around a real share, not a bad row.
    func testASmallNegativeMeansUsedUpAndARoundingHairAboveOneMeansUnused() {
        for fraction in ["-0.0001", "-0.5", "-1"] {
            XCTAssertEqual(used(AntigravityUsageMapper.parseQuotaSummaries([summary(session: fraction)]), "Session"), 100, fraction)
        }
        for fraction in ["1.0000001", "1.001"] {
            XCTAssertEqual(used(AntigravityUsageMapper.parseQuotaSummaries([summary(session: fraction)]), "Session"), 0, fraction)
        }
    }

    func testUsableRemainingFractionBoundaries() {
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(0), 0)
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(-0.0), 0)
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(0.5), 0.5)
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(1), 1)
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(1.001), 1)
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(1.0011))
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(2))
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(-0.01), 0)
        XCTAssertEqual(AntigravityUsageMapper.usableRemainingFraction(-1), 0)
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(-1.0001))
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(.nan))
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(.infinity))
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(-.infinity))
        XCTAssertNil(AntigravityUsageMapper.usableRemainingFraction(.greatestFiniteMagnitude))
    }

    /// Before the fix a bucket holding 5 counted as usable, so the summary read as complete and the
    /// fallback quota path never ran.
    func testASummaryWithABadFractionIsNotComplete() {
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(summary(session: "0.4")))
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(summary(session: "0")))
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(summary(session: "-0.2")))
        for fraction in ["5", "-5", "1.5"] {
            XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(summary(session: fraction)), fraction)
        }
    }

    func testAnArgonWeeklyFractionThatIsNotAShareDropsTheArgonRow() {
        func argon(_ fraction: String) -> [MetricLine]? {
            AntigravityUsageMapper.parseQuotaSummaries([Data("""
            {"groups":[{"displayName":"Gemini 4 Argon","buckets":[
              {"bucketId":"gemini-argon-wtu-weekly","window":"weekly","remainingFraction":\(fraction)}
            ]}, {"displayName":"Gemini Models","buckets":[{"bucketId":"gemini-5h","remainingFraction":0.8}]}]}
            """.utf8)])
        }
        XCTAssertEqual(argon("0.5")?.map(\.label), ["Session", "Argon Weekly"])
        XCTAssertEqual(argon("0")?.map(\.label), ["Session", "Argon Weekly"])
        for fraction in ["7", "-7"] {
            XCTAssertEqual(argon(fraction)?.map(\.label), ["Session"], fraction)
        }
    }
}
