import XCTest
@testable import Cairn

/// Extreme numbers from a provider body must not trap the parsers that convert them to integers.
final class ParserBoundaryTests: XCTestCase {
    func testCodexCreditsSurviveNonFiniteAndHugeCounts() {
        for remaining in [Double.nan, .infinity, -.infinity, 1e300, -1e300] {
            let values = CodexUsageMapper.creditValues(remaining: remaining)
            XCTAssertEqual(values.count, 2)
            XCTAssertTrue(values.allSatisfy { $0.number.isFinite && $0.number >= 0 })
        }
        let whole = CodexUsageMapper.creditValues(remaining: 821.6)
        XCTAssertEqual(whole.last?.number, 821)
    }

    func testMistralRateLimitTextSurvivesHugeRates() throws {
        for rate in ["1e300", "6", "0.5"] {
            let body = Data(#"{"requests_per_second": \#(rate)}"#.utf8)
            let usage = try MistralUsageMapper.map(
                usageBody: Data(#"{"total_cost": 1}"#.utf8), spendLimitBody: nil, rateLimitBody: body
            )
            XCTAssertTrue(usage.lines.contains { $0.label == MistralUsageMapper.rateLimitLabel }, rate)
        }
    }

    func testResetCreditCountRoundsDownAndDoesNotTrap() {
        func count(_ number: Double) -> Int {
            WidgetData(
                title: "Resets", kind: .count, currencyCode: nil, used: 0, limit: nil,
                resetsAt: nil, periodDurationMs: nil, valueTextOverride: nil, unboundedValueWord: nil,
                values: [MetricValue(number: number, kind: .count)], sessionStartSignal: nil
            ).resetCreditCount
        }
        XCTAssertEqual(count(3.9), 3)
        XCTAssertEqual(count(0), 0)
        XCTAssertEqual(count(.nan), 0)
        XCTAssertEqual(count(.infinity), 0)
        XCTAssertGreaterThan(count(1e20), 0)
        XCTAssertLessThan(count(-1e20), 0)
    }

    func testCopilotResetDateDoesNotRollAnImpossibleDay() throws {
        func usage(_ reset: String) throws -> ProviderUsage {
            try CopilotUsageMapper.map(body: [
                "copilot_plan": "individual",
                "quota_reset_date": reset,
                "quota_snapshots": [
                    "premium_interactions": [
                        "entitlement": 300, "remaining": 240, "percent_remaining": 80
                    ] as [String: Any]
                ]
            ])
        }
        guard case .progress(_, _, _, _, let rolled, _) = try usage("2026-02-31").lines.first else {
            return XCTFail("expected a credits meter")
        }
        XCTAssertNil(rolled)
        guard case .progress(_, _, _, _, let reset, _) = try usage("2026-12-01").lines.first else {
            return XCTFail("expected a credits meter")
        }
        XCTAssertEqual(reset, CairnISO8601.utcDay(from: "2026-12-01"))
        guard case .progress(_, _, _, _, let leap, _) = try usage("2024-02-29").lines.first else {
            return XCTFail("expected a credits meter")
        }
        XCTAssertEqual(leap, CairnISO8601.utcDay(from: "2024-02-29"))
    }

    func testClaudeUsageSkipsNullWindowsAndRejectsErrorStatuses() throws {
        let body = Data(#"""
        {"five_hour":{"utilization":null},"seven_day":{"utilization":12,"resets_at":"2026-02-31T00:00:00Z"},"extra_usage":null}
        """#.utf8)
        let lines = try ClaudeUsageMapper.mapUsageResponse(HTTPResponse(statusCode: 200, headers: [:], body: body))
        XCTAssertEqual(lines.map(\.label), ["Weekly"])
        guard case .progress(_, _, _, _, let resetsAt, _) = lines[0] else {
            return XCTFail("expected the weekly window")
        }
        XCTAssertNil(resetsAt)

        let empty = Data(#"{"five_hour":[],"seven_day":{},"limits":[]}"#.utf8)
        XCTAssertEqual(
            try ClaudeUsageMapper.mapUsageResponse(HTTPResponse(statusCode: 200, headers: [:], body: empty)),
            []
        )

        XCTAssertThrowsError(try ClaudeUsageMapper.mapUsageResponse(
            HTTPResponse(statusCode: 403, headers: [:], body: Data(#"{"error":{"type":"permission_error"}}"#.utf8))
        )) { XCTAssertEqual($0 as? ProviderError, .signInExpired(.claude)) }

        XCTAssertThrowsError(try ClaudeUsageMapper.mapUsageResponse(
            HTTPResponse(statusCode: 404, headers: [:], body: Data(#"{"error":"missing"}"#.utf8))
        )) { XCTAssertEqual($0 as? ProviderError, .requestFailed(404)) }
    }

    func testMistralDropsANegativeRateLimitInsteadOfShowingIt() throws {
        let usage = try MistralUsageMapper.map(
            usageBody: Data(#"{"total_cost": 1}"#.utf8), spendLimitBody: nil,
            rateLimitBody: Data(#"{"requests_per_second": -1e300}"#.utf8)
        )
        XCTAssertEqual(usage.lines.map(\.label), [MistralUsageMapper.spendLabel])
    }

    func testMistralCategoryCostsThatSumToInfinityAreAnInvalidResponse() {
        let body = #"{"consumption": {"chat": {"cost": 1e308}, "ocr": {"cost": 1e308}}}"#
        XCTAssertThrowsError(try MistralUsageMapper.map(usageBody: Data(body.utf8), spendLimitBody: nil, rateLimitBody: nil)) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
        let large = #"{"consumption": {"chat": {"cost": 1e308}, "ocr": {"cost": 1e307}}}"#
        XCTAssertNoThrow(try MistralUsageMapper.map(usageBody: Data(large.utf8), spendLimitBody: nil, rateLimitBody: nil))
    }

    func testMistralPersonalToleratesAMissingOrOddResetDate() throws {
        func response(_ body: String) -> HTTPResponse {
            HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        }
        let subscription = response(#"{"plan_name": "  "}"#)
        for reset in ["", ",\"reset_at\": \"\"", #","reset_at": "not a date""#, #","reset_at": 1e300"#] {
            let budget = response(#"{"vibe_budget": {"usage_percentage": 42\#(reset)}}"#)
            let usage = try MistralUsageMapper.mapPersonal(subscriptionResponse: subscription, budgetResponse: budget)
            XCTAssertNil(usage.plan)
            XCTAssertEqual(usage.lines.count, 1, reset)
        }
    }
}
