import XCTest
@testable import Cairn

/// What the Personal account (Beta) read does with answers the happy-path tests in
/// MistralUsageMappingTests don't send: missing or odd fields, out-of-range percentages, unusable reset
/// times, and mixed status codes. Mapper only: no network and no Keychain.
final class MistralPersonalEdgeCaseTests: XCTestCase {
    private static let subscription = #"{"plan_name": "Pro"}"#
    private static let resetSeconds: TimeInterval = 1_798_761_600
    private static let noBudgetNotice = "No Vibe budget reported for this account."
    private static let permissionNotice = "This API key does not have permission to view Vibe usage."

    private func budget(percentage: String = "42.5", resetAt: String? = nil) -> String {
        let reset = resetAt.map { #", "reset_at": \#($0)"# } ?? ""
        return #"{"vibe_budget": {"usage_percentage": \#(percentage), "initial_budget": 100.0\#(reset)}}"#
    }

    private func map(subscription: String = MistralPersonalEdgeCaseTests.subscription, budget: String) throws -> ProviderUsage {
        try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(subscription),
            budgetResponse: .json(budget)
        )
    }

    // MARK: - Plan

    func testAMissingPlanNameStillMapsTheBudget() throws {
        let usage = try map(subscription: "{}", budget: budget(resetAt: #""2027-01-01T00:00:00Z""#))
        XCTAssertNil(usage.plan)
        XCTAssertNil(usage.notice)
        XCTAssertEqual(usage.lines, [.percent(MistralUsageMapper.vibePlanLabel, 42.5, resetsAt: Date(timeIntervalSince1970: Self.resetSeconds))])
    }

    func testABlankOrNonTextPlanNameIsNoPlan() throws {
        for body in [#"{"plan_name": ""}"#, #"{"plan_name": "   "}"#, #"{"plan_name": 5}"#, #"{"plan_name": null}"#, "not json"] {
            let usage = try map(subscription: body, budget: budget())
            XCTAssertNil(usage.plan, body)
            XCTAssertEqual(usage.lines.count, 1, "\(body) must not cost the budget its row")
        }
    }

    func testThePlanNameIsTrimmed() throws {
        XCTAssertEqual(try map(subscription: #"{"plan_name": "  Pro  "}"#, budget: budget()).plan, "Pro")
    }

    // MARK: - Budget

    func testAMissingOrUnreadableVibeBudgetIsANoticeNeverARow() throws {
        let bodies = [
            "{}",
            "not json",
            #"{"vibe_budget": null}"#,
            #"{"vibe_budget": "none"}"#,
            #"{"vibe_budget": []}"#,
            #"{"vibe_budget": {}}"#,
            #"{"vibe_budget": {"initial_budget": 100}}"#,
            #"{"vibe_budget": {"usage_percentage": null}}"#,
            #"{"vibe_budget": {"usage_percentage": true}}"#,
            #"{"vibe_budget": {"usage_percentage": "lots"}}"#,
        ]
        for body in bodies {
            let usage = try map(budget: body)
            XCTAssertEqual(usage.plan, "Pro", body)
            XCTAssertTrue(usage.lines.isEmpty, body)
            XCTAssertEqual(usage.notice, Self.noBudgetNotice, body)
        }
    }

    func testAPercentageOver100ClampsAt100() throws {
        for value in ["100.5", "140", "100000"] {
            XCTAssertEqual(try map(budget: budget(percentage: value)).lines, [.percent(MistralUsageMapper.vibePlanLabel, 100)], value)
        }
    }

    func testANegativePercentageClampsAtZero() throws {
        for value in ["-0.1", "-5", "-1000"] {
            XCTAssertEqual(try map(budget: budget(percentage: value)).lines, [.percent(MistralUsageMapper.vibePlanLabel, 0)], value)
        }
    }

    func testAPercentageSentAsTextOrAnIntegerIsRead() throws {
        for (value, expected) in [(#""55""#, 55.0), (#"" 7.5 ""#, 7.5), ("55", 55.0), ("0", 0.0)] {
            XCTAssertEqual(try map(budget: budget(percentage: value)).lines, [.percent(MistralUsageMapper.vibePlanLabel, expected)], value)
        }
    }

    // MARK: - Reset time

    func testAMissingOrMalformedResetTimeLeavesTheRowWithoutACountdown() throws {
        let literals: [String?] = [
            nil, #""not a date""#, "\"\"", #""   ""#, #""nan""#, #""inf""#, #""-inf""#, "null", "true", "[]", "{}"
        ]
        for literal in literals {
            let usage = try map(budget: budget(resetAt: literal))
            XCTAssertNil(usage.notice, literal ?? "absent")
            XCTAssertEqual(usage.lines, [.percent(MistralUsageMapper.vibePlanLabel, 42.5)], literal ?? "absent")
        }
    }

    func testAnEpochResetTimeInSecondsOrMillisecondsIsRead() throws {
        let literals = ["1798761600", "1798761600000", #""1798761600""#, #""1798761600000""#]
        for literal in literals {
            XCTAssertEqual(
                try map(budget: budget(resetAt: literal)).lines,
                [.percent(MistralUsageMapper.vibePlanLabel, 42.5, resetsAt: Date(timeIntervalSince1970: Self.resetSeconds))],
                literal
            )
        }
    }

    // MARK: - Status codes

    func testBothCallsRejectedIsOneRejectedKey() {
        XCTAssertThrowsError(
            try MistralUsageMapper.mapPersonal(
                subscriptionResponse: .json("{}", status: 401),
                budgetResponse: .json("{}", status: 401)
            )
        ) { error in
            XCTAssertEqual(error as? ProviderError, .keyRejected("Mistral rejected the API key."))
        }
    }

    func testARejectedKeyOutranksEveryOtherStatusOnTheOtherCall() {
        let other = [403, 404, 500]
        let pairs: [(Int, Int)] = other.map { (401, $0) } + other.map { ($0, 401) }
        for (subscriptionStatus, budgetStatus) in pairs {
            XCTAssertThrowsError(
                try MistralUsageMapper.mapPersonal(
                    subscriptionResponse: .json("{}", status: subscriptionStatus),
                    budgetResponse: .json("{}", status: budgetStatus)
                ),
                "subscription \(subscriptionStatus), budget \(budgetStatus)"
            ) { error in
                XCTAssertEqual(error as? ProviderError, .keyRejected("Mistral rejected the API key."))
            }
        }
    }

    func testASubscriptionReadWithAForbiddenBudgetKeepsTheTrimmedPlanAndShowsNoRows() throws {
        let usage = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json(#"{"plan_name": "  Pro  "}"#),
            budgetResponse: .json(#"{"message": "forbidden"}"#, status: 403)
        )
        XCTAssertEqual(usage.plan, "Pro")
        XCTAssertTrue(usage.lines.isEmpty)
        XCTAssertEqual(usage.notice, Self.permissionNotice)

        let planless = try MistralUsageMapper.mapPersonal(
            subscriptionResponse: .json("{}"),
            budgetResponse: .json("{}", status: 403)
        )
        XCTAssertNil(planless.plan)
        XCTAssertTrue(planless.lines.isEmpty)
        XCTAssertEqual(planless.notice, Self.permissionNotice)
    }

    func testAServerErrorOnTheBudgetIsAFailureEvenWhenTheSubscriptionIsFine() {
        for status in [400, 500, 503] {
            XCTAssertThrowsError(
                try MistralUsageMapper.mapPersonal(
                    subscriptionResponse: .json(Self.subscription),
                    budgetResponse: .json("{}", status: status)
                ),
                "budget \(status)"
            ) { error in
                XCTAssertEqual(error as? ProviderError, .requestFailed(status), "budget \(status)")
            }
        }
    }

    func testATooManyRequestsAnswerOnEitherCallIsTheProvidersWaitNotAFailure() {
        for (subscriptionStatus, budgetStatus) in [(429, 200), (200, 429)] {
            XCTAssertThrowsError(
                try MistralUsageMapper.mapPersonal(
                    subscriptionResponse: .json(Self.subscription, status: subscriptionStatus),
                    budgetResponse: .json(budget(), status: budgetStatus)
                ),
                "subscription \(subscriptionStatus), budget \(budgetStatus)"
            ) { error in
                guard case ProviderError.rateLimited = error else {
                    return XCTFail("expected rateLimited, got \(error)")
                }
            }
        }
    }
}
