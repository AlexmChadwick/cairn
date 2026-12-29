import XCTest
@testable import Cairn

final class MistralUsageMappingTests: XCTestCase {
    // The Admin API usage read: the running month's cost, its per-category consumption, and the
    // organization's billing currency. Field names follow the Admin API reference; this provider
    // draft has not been verified against the live Enterprise API.
    private let liveUsage = #"""
    {
      "start_date": "2026-08-01",
      "end_date": "2026-08-31",
      "currency": "EUR",
      "total_cost": 128.42,
      "consumption": {
        "chat": {"cost": 96.5, "requests": 1204},
        "completion": {"cost": 18.2, "requests": 830},
        "ocr": {"cost": 2.4, "requests": 96},
        "audio": {"cost": 0.0, "requests": 0},
        "connectors": {"cost": 4.1, "requests": 62},
        "libraries_api": {"cost": 5.1, "requests": 118},
        "fine_tuning": {"cost": 2.1, "requests": 1},
        "vibe_usage": {"cost": 0.02, "requests": 14}
      }
    }
    """#

    private let liveSpendLimit = #"{"spend_limit": {"amount": 500, "currency": "EUR"}}"#

    private let liveRateLimit = #"""
    {
      "requests_per_second": 5,
      "tokens_limits_by_model": [
        {"model": "mistral-large-latest", "tokens_per_minute": 500000}
      ]
    }
    """#

    func testMapsTheMonthAgainstTheSpendLimitAndAddsTheRateLimitBadge() throws {
        let usage = try MistralUsageMapper.map(
            usageBody: Data(liveUsage.utf8),
            spendLimitBody: Data(liveSpendLimit.utf8),
            rateLimitBody: Data(liveRateLimit.utf8)
        )

        XCTAssertNil(usage.plan)
        XCTAssertEqual(usage.lines.count, 2)

        guard case .progress(MistralUsageMapper.spendLabel, let used, let limit, let format, _, let period)? =
            usage.lines.first(where: { $0.label == MistralUsageMapper.spendLabel })
        else { return XCTFail("the month should read against its limit") }
        XCTAssertEqual(used, 128.42, accuracy: 0.001)
        XCTAssertEqual(limit, 500, accuracy: 0.001)
        XCTAssertEqual(format, .currency(code: "EUR"))
        XCTAssertEqual(period, MetricPeriod.monthMs as Int?)

        guard case .badge(MistralUsageMapper.rateLimitLabel, let text)? =
            usage.lines.first(where: { $0.label == MistralUsageMapper.rateLimitLabel })
        else { return XCTFail("the rate limit should read as a badge") }
        XCTAssertEqual(text, "5 req/s")
    }

    func testSpendShowsWithoutItsBarUntilASpendLimitReadSucceedsWithOne() throws {
        for body in [nil, Data(#"{}"#.utf8), Data(#"{"spend_limit": {}}"#.utf8)] {
            let usage = try MistralUsageMapper.map(usageBody: Data(liveUsage.utf8), spendLimitBody: body, rateLimitBody: nil)
            XCTAssertEqual(usage.lines.count, 1, "a failed or unreported limit must not add or break rows")
        }

        let noLimit = try MistralUsageMapper.map(
            usageBody: Data(liveUsage.utf8),
            spendLimitBody: Data(#"{"spend_limit": {"amount": 0}}"#.utf8),
            rateLimitBody: nil
        )
        guard case .values(MistralUsageMapper.spendLabel, let values, _)? = noLimit.lines.first else {
            return XCTFail("a $0 or missing limit leaves the spend without a bar")
        }
        XCTAssertEqual(values, [MetricValue(number: 128.42, kind: .dollars, currencyCode: "EUR")])
    }

    func testCategoryCostsSumWhenTheMonthReportsNoTotal() throws {
        var text = liveUsage
        text = text.replacingOccurrences(of: #""total_cost": 128.42,"#, with: "")
        let usage = try MistralUsageMapper.map(usageBody: Data(text.utf8), spendLimitBody: nil, rateLimitBody: nil)

        guard case .values(_, let values, _)? = usage.lines.first else { return XCTFail("expected the summed categories") }
        XCTAssertEqual(values.first?.number ?? 0, 128.42, accuracy: 0.001)
    }

    func testAnUnusableUsageBodyIsRejected() {
        let bodies = [
            "not-json",
            "{}",
            #"{"consumption": "chat"}"#,
            #"{"consumption": {"chat": 3}}"#,
            #"{"consumption": {"chat": true}}"#,
            #"{"total_cost": "free"}"#
        ]
        for body in bodies {
            XCTAssertThrowsError(try MistralUsageMapper.map(usageBody: Data(body.utf8), spendLimitBody: nil, rateLimitBody: nil), body) { error in
                XCTAssertEqual(error as? ProviderError, .invalidResponse, body)
            }
        }
    }

    func testSpendAtTheCapReportsUsedAgainstTheLimit() throws {
        let usage = try MistralUsageMapper.map(
            usageBody: Data(#"{"total_cost": 500, "currency": "USD"}"#.utf8),
            spendLimitBody: Data(liveSpendLimit.utf8),
            rateLimitBody: nil
        )
        guard case .progress(MistralUsageMapper.spendLabel, let used, let limit, .currency(code: "USD"), _, _)? =
            usage.lines.first
        else { return XCTFail("expected spend meter") }
        XCTAssertEqual(used, 500)
        XCTAssertEqual(limit, 500)
    }

    func testGBPSpendUsesTheReportedCurrencyCode() throws {
        let usage = try MistralUsageMapper.map(
            usageBody: Data(#"{"total_cost": 12.5, "currency": "GBP"}"#.utf8),
            spendLimitBody: Data(#"{"spend_limit": {"amount": 100, "currency": "GBP"}}"#.utf8),
            rateLimitBody: nil
        )
        guard case .progress(_, _, _, .currency(code: "GBP"), _, _)? = usage.lines.first else {
            return XCTFail("expected GBP formatting")
        }
    }

    func testAFractionalRequestRateKeepsItsDecimals() throws {
        let usage = try MistralUsageMapper.map(
            usageBody: Data(liveUsage.utf8),
            spendLimitBody: Data(liveSpendLimit.utf8),
            rateLimitBody: Data(#"{"requests_per_second": 0.5}"#.utf8)
        )
        guard case .badge(_, let text)? = usage.lines.first(where: { $0.label == MistralUsageMapper.rateLimitLabel }) else {
            return XCTFail("the fractional rate should still read as a badge")
        }
        XCTAssertEqual(text, "0.5 req/s")
    }

    // MARK: - Personal Account (Beta) Tests

    private let personalSubscriptionJSON = #"""
    {
      "plan_name": "Pro",
      "vibe_payg_enabled": false
    }
    """#

    private let personalBudgetJSON = #"""
    {
      "vibe_budget": {
        "usage_percentage": 42.5,
        "initial_budget": 100.0,
        "reset_at": "2026-12-01T00:00:00Z",
        "payg_enabled": false
      }
    }
    """#

    func testPersonalDecodesFullPayloadAndMapsPlanAndVibePercentWithReset() throws {
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(personalSubscriptionJSON),
            budgetResponse: .json(personalBudgetJSON)
        )

        XCTAssertEqual(usage.plan, "Pro")
        XCTAssertEqual(usage.lines.count, 1)
        XCTAssertNil(usage.notice)

        guard case .progress(let label, let used, let limit, let format, let resetsAt, _) = usage.lines.first else {
            return XCTFail("expected progress metric")
        }
        XCTAssertEqual(label, "Vibe plan")
        XCTAssertEqual(used, 42.5, accuracy: 0.001)
        XCTAssertEqual(limit, 100, accuracy: 0.001)
        XCTAssertEqual(format, .percent)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-12-01T00:00:00Z"))
    }

    func testPersonalIgnoresUnknownFieldsDefensively() throws {
        let subscription = #"""
        {
          "plan_name": "Team",
          "vibe_payg_enabled": true,
          "unknown_tier": "custom",
          "features": ["a", "b"]
        }
        """#
        let budget = #"""
        {
          "vibe_budget": {
            "usage_percentage": 88.0,
            "initial_budget": 500.0,
            "reset_at": "2026-12-15T12:00:00Z",
            "payg_enabled": true,
            "unannounced_field": {"nested": true}
          },
          "other_budget": 123
        }
        """#
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(subscription),
            budgetResponse: .json(budget)
        )
        XCTAssertEqual(usage.plan, "Team")
        XCTAssertEqual(usage.lines.count, 1)
        guard case .progress(let label, let used, _, _, let resetsAt, _) = usage.lines.first else {
            return XCTFail("expected progress metric")
        }
        XCTAssertEqual(label, "Vibe plan")
        XCTAssertEqual(used, 88.0, accuracy: 0.001)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-12-15T12:00:00Z"))
    }

    func testPersonalHandlesPartialPayloadWithMissingResetAt() throws {
        let budget = #"""
        {
          "vibe_budget": {
            "usage_percentage": 10.0,
            "initial_budget": 50.0
          }
        }
        """#
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(personalSubscriptionJSON),
            budgetResponse: .json(budget)
        )
        XCTAssertEqual(usage.plan, "Pro")
        XCTAssertEqual(usage.lines.count, 1)
        guard case .progress(let label, let used, _, _, let resetsAt, _) = usage.lines.first else {
            return XCTFail("expected progress metric")
        }
        XCTAssertEqual(label, "Vibe plan")
        XCTAssertEqual(used, 10.0, accuracy: 0.001)
        XCTAssertNil(resetsAt)
    }

    func testPersonalEmptyJSONShowsPlanIfAvailableOrFriendlyNote() throws {
        let emptyUsage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json("{}"),
            budgetResponse: .json("{}")
        )
        XCTAssertNil(emptyUsage.plan)
        XCTAssertTrue(emptyUsage.lines.isEmpty)
        XCTAssertEqual(emptyUsage.notice, "No Vibe budget reported for this account.")

        let planOnlyUsage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"plan_name": "Pro"}"#),
            budgetResponse: .json("{}")
        )
        XCTAssertEqual(planOnlyUsage.plan, "Pro")
        XCTAssertTrue(planOnlyUsage.lines.isEmpty)
        XCTAssertEqual(planOnlyUsage.notice, "No Vibe budget reported for this account.")

        let nullBudgetUsage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"plan_name": "Pro"}"#),
            budgetResponse: .json(#"{"vibe_budget": null}"#)
        )
        XCTAssertEqual(nullBudgetUsage.plan, "Pro")
        XCTAssertTrue(nullBudgetUsage.lines.isEmpty)
        XCTAssertEqual(nullBudgetUsage.notice, "No Vibe budget reported for this account.")
    }

    func testPersonal401OnSubscriptionOrBudgetThrowsKeyRejected() {
        XCTAssertThrowsError(
            try MistralUsageMapper.mapPersonal(
                subscriptionResponse: .json("{}", status: 401),
                budgetResponse: .json(personalBudgetJSON)
            )
        ) { error in
            guard case ProviderError.keyRejected(let msg) = error else {
                return XCTFail("expected keyRejected, got \(error)")
            }
            XCTAssertTrue(msg.hasPrefix("Mistral rejected the API key."))
        }

        XCTAssertThrowsError(
            try MistralUsageMapper.mapPersonal(
                subscriptionResponse: .json(personalSubscriptionJSON),
                budgetResponse: .json("{}", status: 401)
            )
        ) { error in
            guard case ProviderError.keyRejected(let msg) = error else {
                return XCTFail("expected keyRejected, got \(error)")
            }
            XCTAssertTrue(msg.hasPrefix("Mistral rejected the API key."))
        }
    }

    func testPersonalBudget403ShowsPlanWithPermissionNotice() throws {
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"plan_name": "Enterprise"}"#),
            budgetResponse: .json(#"{"message": "forbidden"}"#, status: 403)
        )
        XCTAssertEqual(usage.plan, "Enterprise")
        XCTAssertTrue(usage.lines.isEmpty)
        XCTAssertEqual(usage.notice, "This API key does not have permission to view Vibe usage.")
    }

    func testPersonalBudget404ShowsPlanWithNoBudgetNotice() throws {
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"plan_name": "Enterprise"}"#),
            budgetResponse: .json(#"{"message": "not found"}"#, status: 404)
        )
        XCTAssertEqual(usage.plan, "Enterprise")
        XCTAssertTrue(usage.lines.isEmpty)
        XCTAssertEqual(usage.notice, "Mistral reported no Vibe budget for this account.")
    }

    func testPersonalSubscription500ThrowsFailed() {
        XCTAssertThrowsError(
            try MistralUsageMapper.mapPersonal(
                subscriptionResponse: .json("{}", status: 500),
                budgetResponse: .json(personalBudgetJSON)
            )
        ) { error in
            guard case ProviderError.requestFailed(500) = error else {
                return XCTFail("expected requestFailed(500), got \(error)")
            }
        }
    }

    func testPersonalBudget500ThrowsFailed() {
        XCTAssertThrowsError(
            try MistralUsageMapper.mapPersonal(
                subscriptionResponse: .json(personalSubscriptionJSON),
                budgetResponse: .json("{}", status: 500)
            )
        ) { error in
            guard case ProviderError.requestFailed(500) = error else {
                return XCTFail("expected requestFailed(500), got \(error)")
            }
        }
    }

    func testPersonalSubscription403Or404IsAFriendlyNoticeNotAnHTTPError() throws {
        let forbidden = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"message": "forbidden"}"#, status: 403),
            budgetResponse: .json(#"{"message": "forbidden"}"#, status: 403)
        )
        XCTAssertNil(forbidden.plan)
        XCTAssertTrue(forbidden.lines.isEmpty)
        XCTAssertEqual(forbidden.notice, "This API key does not have permission to view Vibe usage.")

        let missing = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json("{}", status: 404),
            budgetResponse: .json("{}", status: 404)
        )
        XCTAssertNil(missing.plan)
        XCTAssertTrue(missing.lines.isEmpty)
        XCTAssertEqual(missing.notice, "Mistral reported no Vibe budget for this account.")
    }

    func testPersonalClampPercentClampsOver100() throws {
        let budget = #"""
        {
          "vibe_budget": {
            "usage_percentage": 140.0,
            "initial_budget": 100.0
          }
        }
        """#
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(personalSubscriptionJSON),
            budgetResponse: .json(budget)
        )
        guard case .progress(_, let used, _, _, _, _) = usage.lines.first else {
            return XCTFail("expected progress")
        }
        XCTAssertEqual(used, 100.0)
    }
}
