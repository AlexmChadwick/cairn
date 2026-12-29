import XCTest
@testable import Cairn

/// Antigravity, Copilot and Grok payloads with impossible dates, out-of-range numbers or no body.
/// Each degrades to no reset time, a clamped value or a thrown invalid response, never a nonsense reading.
final class AntigravityCopilotGrokParserEdgeTests: XCTestCase {
    private func response(_ body: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(statusCode: status, headers: [:], body: Data(body.utf8))
    }

    private func summary(_ buckets: String) -> Data {
        Data(#"{"response":{"groups":[{"displayName":"Gemini","buckets":[\#(buckets)]}]}}"#.utf8)
    }

    func testBoundedDateKeepsOnlyYearsTwoThousandToTwoThousandTwoHundred() {
        XCTAssertNotNil(ProviderParse.bounded(Date(timeIntervalSince1970: 1_793_750_400)))
        XCTAssertNil(ProviderParse.bounded(Date(timeIntervalSince1970: 0)))
        XCTAssertNil(ProviderParse.bounded(Date(timeIntervalSince1970: 946_684_799)))
        XCTAssertNil(ProviderParse.bounded(Date(timeIntervalSince1970: 7_258_118_401)))
        XCTAssertNil(ProviderParse.bounded(.distantFuture))
    }

    func testAntigravityDropsAResetOutsideTheSupportedYears() throws {
        let lines = try XCTUnwrap(AntigravityUsageMapper.parseQuotaSummaries([summary(
            #"{"bucketId":"gemini-5h","remainingFraction":0.5,"resetTime":"1970-01-01T00:00:00Z"},"#
                + #"{"bucketId":"gemini-weekly","remainingFraction":0.25,"resetTime":"9999-12-31T00:00:00Z"}"#
        )]))
        XCTAssertEqual(lines, [
            .percent(AntigravityMetric.sessionLabel, 50, periodMs: MetricPeriod.sessionMs),
            .percent(AntigravityMetric.weeklyLabel, 75, periodMs: MetricPeriod.weekMs)
        ])
    }

    func testAntigravityDropsBucketsWhoseFractionIsNotAFraction() throws {
        let lines = try XCTUnwrap(AntigravityUsageMapper.parseQuotaSummaries([summary(
            #"{"bucketId":"gemini-5h","remainingFraction":1.5},"#
                + #"{"bucketId":"gemini-weekly","remainingFraction":-2},"#
                + #"{"bucketId":"3p-5h","remainingFraction":"half"}"#
        )]))
        XCTAssertEqual(lines, [])
    }

    func testAntigravityTreatsEmptyAndNonJSONBodiesAsNotASummary() {
        XCTAssertNil(AntigravityUsageMapper.parseQuotaSummaries([Data()]))
        XCTAssertNil(AntigravityUsageMapper.parseQuotaSummaries([Data("not json".utf8)]))
    }

    func testCopilotDropsAnImpossibleResetDateAndClampsPercentRemaining() throws {
        let body = #"""
        {"quota_reset_date":"1970-01-01","quota_snapshots":{
        "premium_interactions":{"percent_remaining":250},
        "chat":{"percent_remaining":-50}}}
        """#
        let usage = try CopilotUsageMapper.map(response(body))
        XCTAssertEqual(usage.lines, [
            .percent("Credits", 0, periodMs: CopilotUsageMapper.periodMs),
            .percent("Chat", 100, periodMs: CopilotUsageMapper.periodMs)
        ])
    }

    func testCopilotKeepsAValidResetDate() throws {
        let body = #"{"quota_reset_date":"2026-12-01","quota_snapshots":{"chat":{"percent_remaining":40}}}"#
        let usage = try CopilotUsageMapper.map(response(body))
        XCTAssertEqual(usage.lines, [
            .percent("Chat", 60, resetsAt: CairnISO8601.utcDay(from: "2026-12-01"), periodMs: CopilotUsageMapper.periodMs)
        ])
    }

    func testCopilotRejectsEmptyAndNonObjectBodies() {
        for body in ["", "[]", "null"] {
            XCTAssertThrowsError(try CopilotUsageMapper.map(response(body)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
        }
    }

    func testCopilotOrgTotalsNeverGoNegative() throws {
        let body = #"{"usageItems":[{"product":"Copilot","grossQuantity":-5,"netAmount":-2}]}"#
        let lines = try XCTUnwrap(CopilotOrgBillingMapper.usageLines(response(body)))
        XCTAssertEqual(lines, [
            .values(label: "Org Credits", values: [MetricValue(number: 0, kind: .count, label: "credits")]),
            .values(label: "Org Spend", values: [MetricValue(number: 0, kind: .dollars)])
        ])
    }

    func testCopilotOrgRejectsABodyThatIsNotAUsageReport() {
        XCTAssertNil(CopilotOrgBillingMapper.usageLines(response("")))
        XCTAssertNil(CopilotOrgBillingMapper.usageLines(response("{}")))
        XCTAssertNil(CopilotOrgBillingMapper.usageLines(response(#"{"usageItems":[{"product":"Copilot","grossQuantity":"many"}]}"#)))
    }

    private func grokBody(start: String, end: String, extra: String = "") -> String {
        #"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"\#(start)","end":"\#(end)"}\#(extra)}}"#
    }

    func testGrokRejectsAPeriodOutsideTheSupportedYears() {
        let bodies = [
            grokBody(start: "0001-01-01T00:00:00Z", end: "2026-07-07T00:00:00Z"),
            grokBody(start: "2026-07-01T00:00:00Z", end: "9999-12-31T00:00:00Z")
        ]
        for body in bodies {
            XCTAssertThrowsError(try GrokUsageMapper.mapCreditsConfig(response(body)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
        }
    }

    func testGrokClampsPercentAndIgnoresANegativeCap() throws {
        let body = grokBody(
            start: "2026-07-01T00:00:00Z", end: "2026-07-08T00:00:00Z",
            extra: #","creditUsagePercent":450,"onDemandCap":{"val":-5}"#
        )
        let usage = try GrokUsageMapper.mapCreditsConfig(response(body))
        XCTAssertEqual(usage.lines.count, 1)
        guard case .progress(_, let used, let limit, _, _, _)? = usage.lines.first else {
            return XCTFail("expected a usage row")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(limit, 100)
    }

    func testGrokRejectsEmptyAndEmptyObjectBodies() {
        for body in ["", "{}", "[]"] {
            XCTAssertThrowsError(try GrokUsageMapper.mapCreditsConfig(response(body)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
        }
    }
}
