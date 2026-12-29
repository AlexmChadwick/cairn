import XCTest
@testable import Cairn

/// Fields that are out of range, negative or the wrong type degrade to no reset time or a clamped
/// percent. They never trap and never show a nonsense date or amount.
final class ParserHardeningTests: XCTestCase {
    private func response(_ body: String) -> HTTPResponse {
        HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
    }

    private func resetDate(_ line: MetricLine?) -> Date? {
        guard case .progress(_, _, _, _, let resetsAt, _)? = line else { return nil }
        return resetsAt
    }

    func testEpochDateRejectsOutOfRangeAndNonFiniteSeconds() {
        XCTAssertNotNil(ProviderParse.date(epochSeconds: 1_793_750_400))
        for seconds in [0, -1, 1e300, -1e300, 1e11, Double.nan, .infinity] {
            XCTAssertNil(ProviderParse.date(epochSeconds: seconds), "\(seconds)")
        }
    }

    func testCodexDropsAnOutOfRangeResetAndClampsPercent() throws {
        let body = #"""
        {"rate_limit":{"primary_window":{"used_percent":4500,"limit_window_seconds":18000,"reset_at":1e300},
        "secondary_window":{"used_percent":-5,"limit_window_seconds":604800,"reset_after_seconds":-99999}}}
        """#
        let usage = try CodexUsageMapper.mapUsageResponse(response(body))
        let session = usage.lines.first { $0.label == "Session" }
        let weekly = usage.lines.first { $0.label == "Weekly" }
        guard case .progress(_, let sessionUsed, _, _, _, _)? = session,
              case .progress(_, let weeklyUsed, _, _, _, _)? = weekly
        else { return XCTFail("expected both windows") }
        XCTAssertEqual(sessionUsed, 100)
        XCTAssertEqual(weeklyUsed, 0)
        XCTAssertNil(resetDate(session))
        XCTAssertNil(resetDate(weekly))
    }

    func testCodexCreditLimitDropsAnOutOfRangeReset() throws {
        let body = #"""
        {"spend_control":{"individual_limit":{"used":"10","limit":"100","reset_at":1e300}}}
        """#
        let usage = try CodexUsageMapper.mapUsageResponse(response(body))
        XCTAssertNil(resetDate(usage.lines.first { $0.label == "Credit Limit" }))
    }

    func testClaudeClampsPercentAndDropsAnOutOfRangeReset() throws {
        let lines = try ClaudeUsageMapper.mapUsageResponse(
            response(#"{"five_hour":{"utilization":9999,"resets_at":1e300},"seven_day":{"utilization":-3,"resets_at":"x"}}"#)
        )
        guard case .progress(_, let session, _, _, let sessionReset, _)? = lines.first(where: { $0.label == "Session" }),
              case .progress(_, let weekly, _, _, _, _)? = lines.first(where: { $0.label == "Weekly" })
        else { return XCTFail("expected both windows") }
        XCTAssertEqual(session, 100)
        XCTAssertEqual(weekly, 0)
        XCTAssertNil(sessionReset)
    }

    func testClaudeExtraUsageIgnoresAbsurdDecimalPlacesAndNegativeSpend() throws {
        let lines = try ClaudeUsageMapper.mapUsageResponse(response(
            #"{"extra_usage":{"is_enabled":true,"used_credits":-500,"currency":"USD","decimal_places":400}}"#
        ))
        guard case .values(_, let values, _)? = lines.first(where: { $0.label == "Extra usage spent" }) else {
            return XCTFail("expected the extra usage line")
        }
        XCTAssertEqual(values.first?.number, 0)

        let sane = try ClaudeUsageMapper.mapUsageResponse(response(
            #"{"extra_usage":{"is_enabled":true,"used_credits":1234,"currency":"USD","decimal_places":-3}}"#
        ))
        guard case .values(_, let saneValues, _)? = sane.first(where: { $0.label == "Extra usage spent" }) else {
            return XCTFail("expected the extra usage line")
        }
        XCTAssertEqual(saneValues.first?.number ?? 0, 12.34, accuracy: 0.0001)
    }

    func testDevinDropsAnOutOfRangeResetKeepsTheQuota() throws {
        let body = #"{"userStatus":{"planStatus":{"weeklyQuotaRemainingPercent":40,"weeklyQuotaResetAtUnix":"99999999999999"}}}"#
        let usage = try DevinUsageMapper.map(Data(body.utf8))
        XCTAssertEqual(usage.lines, [.percent("Weekly quota", 60, resetsAt: nil, periodMs: MetricPeriod.weekMs)])
    }

    func testZAIDropsAnOutOfRangeReset() throws {
        let body = #"{"code":200,"data":{"limits":[{"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":10,"nextResetTime":1e300}]},"success":true}"#
        let lines = try ZAIUsageMapper.mapQuota(Data(body.utf8))
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(lines.allSatisfy { resetDate($0) == nil })
    }

    func testCursorEventWithAnImpossibleTimestampRejectsThePage() {
        for stamp in [#""0""#, #""-5""#, "1e300"] {
            let body = #"{"totalUsageEventsCount":1,"usageEventsDisplay":[{"timestamp":\#(stamp)}]}"#
            XCTAssertNil(CursorUsageEvents.parsePage(Data(body.utf8)), stamp)
        }
    }
}
