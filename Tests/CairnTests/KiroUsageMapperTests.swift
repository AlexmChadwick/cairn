import XCTest
@testable import Cairn

/// Fixtures follow the shape of Kiro's `GetUsageLimits` answer as open-source trackers recorded it. The
/// values and the user are made up.
final class KiroUsageMapperTests: XCTestCase {
    static let power = """
    {"daysUntilReset":0,"limits":[],"nextDateReset":1.7882208E9,
     "overageConfiguration":{"__type":"com.amazon.aws.codewhisperer#OverageConfiguration","overageStatus":"ENABLED"},
     "subscriptionInfo":{"overageCapability":"OVERAGE_CAPABLE","subscriptionTitle":"KIRO POWER","type":"Q_DEVELOPER_STANDALONE_POWER"},
     "usageBreakdownList":[{"bonuses":[],"currency":"USD","currentOverages":3603,"currentOveragesWithPrecision":3603.49,
       "currentUsage":13603,"currentUsageWithPrecision":13603.49,"displayName":"Credit","nextDateReset":1.7882208E9,
       "overageCap":10000,"overageCapWithPrecision":10000.0,"overageCharges":144.14,"overageCredits":[],
       "overageRate":0.04,"resourceType":"CREDIT","unit":"INVOCATIONS","usageLimit":10000,"usageLimitWithPrecision":10000.0}],
     "userInfo":{"email":"kiro@example.com","userId":"user-fixture-1"}}
    """

    static let freeWithTrial = """
    {"nextDateReset":"2026-12-01T00:00:00.000Z",
     "overageConfiguration":{"overageStatus":"DISABLED"},
     "subscriptionInfo":{"subscriptionTitle":"KIRO FREE","type":"Q_DEVELOPER_STANDALONE_FREE"},
     "usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":12,"currentUsageWithPrecision":12.5,
       "usageLimit":50,"usageLimitWithPrecision":50.0,
       "freeTrialInfo":{"freeTrialStatus":"ACTIVE","currentUsageWithPrecision":120.25,"usageLimitWithPrecision":500.0,
         "freeTrialExpiry":1.7900000E9},
       "bonuses":[{"bonusCode":"FIXTURE","status":"ACTIVE","currentUsage":10,"usageLimit":100},
                  {"bonusCode":"OLD","status":"EXPIRED","currentUsage":0,"usageLimit":250}]}]}
    """

    /// The shape kiro-cli's `/usage` printed for a Student account (4.15 of 1000). Only the plan name and the
    /// numbers are real; the user and the reset are made up.
    static let student = """
    {"nextDateReset":1.7960832E9,
     "overageConfiguration":{"overageStatus":"DISABLED"},
     "subscriptionInfo":{"subscriptionTitle":"KIRO STUDENT"},
     "usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":4,"currentUsageWithPrecision":4.15,
       "usageLimit":1000,"usageLimitWithPrecision":1000.0,"bonuses":[]}]}
    """

    func testAStudentPlanShowsItsFractionalCredits() throws {
        let usage = try KiroUsageMapper.map(Data(Self.student.utf8))

        XCTAssertEqual(usage.plan, "Student")
        XCTAssertEqual(usage.lines.map(\.label), ["Credits"])
        guard case .progress(_, let used, let limit, .count(suffix: "credits"), let resetsAt, _) = usage.lines[0] else {
            return XCTFail("credits should read against the plan's limit")
        }
        XCTAssertEqual(used, 4.15, accuracy: 0.0001)
        XCTAssertEqual(limit, 1000, accuracy: 0.001)
        XCTAssertEqual(resetsAt, Date(timeIntervalSince1970: 1_796_083_200))
    }

    func testAGrantFieldThatIsPresentButInvalidIsAChangedAnswer() {
        let grants = [
            #"{"status":"ACTIVE","currentUsage":1,"usageLimit":-5}"#,
            #"{"status":"ACTIVE","currentUsage":-1,"usageLimit":5}"#,
            #"{"status":"ACTIVE","currentUsage":"lots","usageLimit":5}"#,
            #"{"status":"ACTIVE","currentUsage":1,"usageLimit":"many"}"#,
            #"{"status":"ACTIVE","currentUsage":1,"usageLimit":[5]}"#,
            #"{"status":"ACTIVE","currentUsage":true,"usageLimit":5}"#
        ]
        for grant in grants {
            for key in ["bonuses", "freeTrialInfo"] {
                let value = key == "bonuses" ? "[\(grant)]" : grant
                let body = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"\#(key)":\#(value)}]}"#
                XCTAssertThrowsError(try KiroUsageMapper.map(Data(body.utf8)), body) { error in
                    XCTAssertEqual(error as? ProviderError, .invalidResponse, body)
                }
            }
        }
    }

    func testGrantContainersOfTheWrongTypeAreAChangedAnswer() throws {
        let wrong = [
            #""bonuses":{"status":"ACTIVE"}"#,
            #""bonuses":"none""#,
            #""bonuses":[1,2]"#,
            #""bonuses":[{"status":"ACTIVE"},"x"]"#,
            #""freeTrialInfo":[]"#,
            #""freeTrialInfo":"trial""#,
            #""freeTrialInfo":5"#
        ]
        for field in wrong {
            let body = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,\#(field)}]}"#
            XCTAssertThrowsError(try KiroUsageMapper.map(Data(body.utf8)), body) { error in
                XCTAssertEqual(error as? ProviderError, .invalidResponse, body)
            }
        }
        let empty = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"bonuses":[]}]}"#
        XCTAssertNoThrow(try KiroUsageMapper.map(Data(empty.utf8)), "an empty list is still a list")
    }

    func testGrantTotalsThatOverflowAreAChangedAnswer() {
        let body = """
        {"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,
          "bonuses":[{"status":"ACTIVE","currentUsage":1e308,"usageLimit":1.7e308},
                     {"status":"ACTIVE","currentUsage":1e308,"usageLimit":1.7e308}]}]}
        """
        XCTAssertThrowsError(try KiroUsageMapper.map(Data(body.utf8))) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
        let single = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"bonuses":[{"status":"ACTIVE","currentUsage":1e308,"usageLimit":1.7e308}]}]}"#
        XCTAssertNoThrow(try KiroUsageMapper.map(Data(single.utf8)), "one large grant is still finite")
    }

    func testANullGrantFieldCountsAsAbsent() throws {
        let nullUsage = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"bonuses":[{"status":"ACTIVE","currentUsage":null,"usageLimit":20}]}]}"#
        XCTAssertEqual(try KiroUsageMapper.map(Data(nullUsage.utf8)).lines.map(\.label), ["Credits", "Bonus Credits"])
        let nullLimit = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"bonuses":[{"status":"ACTIVE","currentUsage":3,"usageLimit":null}]}]}"#
        XCTAssertEqual(try KiroUsageMapper.map(Data(nullLimit.utf8)).lines.map(\.label), ["Credits"])
        let nullPrecision = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"currentUsageWithPrecision":null,"usageLimit":50}]}"#
        XCTAssertEqual(try KiroUsageMapper.map(Data(nullPrecision.utf8)).lines.map(\.label), ["Credits"])
    }

    func testAnExpiredGrantIsNotReadSoItsFieldsDoNotMatter() throws {
        let body = #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1,"usageLimit":50,"bonuses":[{"status":"EXPIRED","currentUsage":-1,"usageLimit":9}]}]}"#
        XCTAssertEqual(try KiroUsageMapper.map(Data(body.utf8)).lines.map(\.label), ["Credits"])
    }

    func testAPowerPlanShowsItsCreditsAndCappedOverage() throws {
        let usage = try KiroUsageMapper.map(Data(Self.power.utf8))

        XCTAssertEqual(usage.plan, "Power")
        XCTAssertEqual(usage.lines.map(\.label), ["Credits", "Extra Usage"])
        guard case .progress("Credits", let used, let limit, .count(suffix: "credits"), let resetsAt, let period) = usage.lines[0] else {
            return XCTFail("credits should read against the plan's limit")
        }
        XCTAssertEqual(used, 10_000, accuracy: 0.001, "the overage is not plan usage")
        XCTAssertEqual(limit, 10_000, accuracy: 0.001)
        XCTAssertEqual(resetsAt, Date(timeIntervalSince1970: 1_788_220_800))
        XCTAssertEqual(period, MetricPeriod.monthMs)
        guard case .progress("Extra Usage", let overage, let cap, .count(suffix: "credits"), _, _) = usage.lines[1] else {
            return XCTFail("overage should read against its cap")
        }
        XCTAssertEqual(overage, 3_603.49, accuracy: 0.001)
        XCTAssertEqual(cap, 10_000, accuracy: 0.001)
    }

    func testAFreePlanAddsActiveTrialAndBonusCreditsAndHidesDisabledOverage() throws {
        let usage = try KiroUsageMapper.map(Data(Self.freeWithTrial.utf8))

        XCTAssertEqual(usage.plan, "Free")
        XCTAssertEqual(usage.lines.map(\.label), ["Credits", "Bonus Credits"])
        guard case .progress(_, let used, let limit, _, let resetsAt, _) = usage.lines[0] else { return XCTFail() }
        XCTAssertEqual(used, 12.5, accuracy: 0.001, "the fractional count wins over the whole one")
        XCTAssertEqual(limit, 50, accuracy: 0.001)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-12-01T00:00:00.000Z"), "an ISO date reads too")
        guard case .progress(_, let bonusUsed, let bonusLimit, .count(suffix: "credits"), nil, nil) = usage.lines[1] else {
            return XCTFail("bonus credits have no monthly reset")
        }
        XCTAssertEqual(bonusUsed, 130.25, accuracy: 0.001, "the trial and the active bonus, not the expired one")
        XCTAssertEqual(bonusLimit, 600, accuracy: 0.001)
    }

    func testPlanUsageCountingBonusSpendStopsAtThePlanLimit() throws {
        let body = """
        {"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1200,"usageLimit":1000,
          "bonuses":[{"status":"ACTIVE","currentUsage":200,"usageLimit":500}]}]}
        """
        let usage = try KiroUsageMapper.map(Data(body.utf8))
        guard case .progress(_, let used, let limit, _, _, _) = usage.lines[0] else { return XCTFail() }
        XCTAssertEqual(used, limit)
    }

    func testOverageOnWithoutACapShowsTheCount() throws {
        let body = """
        {"overageConfiguration":{"overageStatus":"ENABLED"},
         "usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":1040,"currentOverages":40,"usageLimit":1000}]}
        """
        let usage = try KiroUsageMapper.map(Data(body.utf8))
        XCTAssertEqual(usage.lines.last, .values(label: "Extra Usage", values: [MetricValue(number: 40, kind: .count, label: "credits")]))
        XCTAssertNil(usage.plan)
    }

    func testAnAnswerWithoutCreditsSaysSo() {
        let body = #"{"usageBreakdownList":[]}"#
        XCTAssertThrowsError(try KiroUsageMapper.map(Data(body.utf8))) { error in
            XCTAssertEqual(error as? ProviderError, .unavailable("Kiro reports no credits for this account."))
        }
    }

    func testAChangedAnswerIsInvalid() {
        for body in [
            #"{"limits":[]}"#,
            #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":-1,"usageLimit":50}]}"#,
            #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":"lots","usageLimit":50}]}"#,
            #"{"usageBreakdownList":[{"resourceType":"CREDIT","currentUsage":5,"currentOverages":9,"usageLimit":50}]}"#,
            #"{"usageBreakdownList":[{"resourceType":"CREDIT","usageLimit":50}]}"#
        ] {
            XCTAssertThrowsError(try KiroUsageMapper.map(Data(body.utf8)), body) { error in
                XCTAssertEqual(error as? ProviderError, .invalidResponse, body)
            }
        }
    }

    func testTheUserInfoNamesTheAccount() throws {
        let info = try XCTUnwrap(KiroUsageMapper.userInfo(Data(Self.power.utf8)))
        XCTAssertEqual(info.email, "kiro@example.com")
        XCTAssertEqual(info.userID, "user-fixture-1")
        XCTAssertNil(KiroUsageMapper.userInfo(Data(#"{"userInfo":{"email":"  "}}"#.utf8)))
    }

    func testPlanNamesDropTheKiroPrefix() {
        XCTAssertEqual(KiroUsageMapper.planName(["subscriptionTitle": "KIRO PRO+"]), "Pro+")
        XCTAssertEqual(KiroUsageMapper.planName(["subscriptionTitle": "KIRO PRO MAX"]), "Pro Max")
        XCTAssertEqual(KiroUsageMapper.planName(["subscriptionTitle": "Kiro"]), "Kiro")
        XCTAssertNil(KiroUsageMapper.planName([:]))
    }

    func testOnlyKnownRefusalReasonsHaveAMessage() {
        XCTAssertEqual(KiroUsageMapper.refusalMessage(reason: "FEATURE_NOT_SUPPORTED"), "Kiro doesn’t share usage for this account.")
        XCTAssertNotNil(KiroUsageMapper.refusalMessage(reason: "TemporarilySuspended"))
        XCTAssertNil(KiroUsageMapper.refusalMessage(reason: "SOMETHING_NEW"))
    }

    func testOnlyKnownRegionsGetAUsageHost() {
        XCTAssertEqual(KiroUsageClient.endpoint(profileARN: nil)?.host, "codewhisperer.us-east-1.amazonaws.com")
        XCTAssertEqual(KiroUsageClient.endpoint(profileARN: "arn:aws:codewhisperer:us-east-1:000000000000:profile/FIXTURE")?.host,
                       "codewhisperer.us-east-1.amazonaws.com")
        XCTAssertEqual(KiroUsageClient.endpoint(profileARN: "arn:aws:codewhisperer:eu-central-1:000000000000:profile/FIXTURE")?.host,
                       "q.eu-central-1.amazonaws.com")
        XCTAssertNil(KiroUsageClient.endpoint(profileARN: "arn:aws:codewhisperer:ap-south-1:000000000000:profile/FIXTURE"))
        XCTAssertNil(KiroUsageClient.endpoint(profileARN: "arn:aws:codewhisperer:us-east-1:000000000000:profile/"))
        XCTAssertNil(KiroUsageClient.endpoint(profileARN: "not an arn"))
    }
}
