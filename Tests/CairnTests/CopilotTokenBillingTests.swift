import XCTest
@testable import Cairn

/// Copilot accounts on token-based billing count AI credits in `premium_interactions`: `credits_used`
/// next to the `entitlement` / `remaining` allowance GitHub has always sent there.
final class CopilotTokenBillingTests: XCTestCase {
    private func map(_ premium: String, chat: String = #"{"entitlement":0,"remaining":0,"percent_remaining":100}"#) throws -> ProviderUsage {
        try CopilotUsageMapper.map(body: XCTUnwrap(ProviderParse.jsonObject(Data(#"""
        {"copilot_plan":"individual","token_based_billing":true,"quota_reset_date":"2026-12-01",
         "quota_snapshots":{"chat":\#(chat),"completions":\#(chat),"premium_interactions":\#(premium)}}
        """#.utf8))))
    }

    func testAnAllowanceOfZeroShowsTheCountTitledCreditsUsed() throws {
        let usage = try map(#"{"entitlement":0,"remaining":0,"percent_remaining":100,"credits_used":200}"#)
        XCTAssertEqual(usage.plan, "Individual")
        XCTAssertEqual(usage.lines, [.values(label: "Credits", values: [MetricValue(number: 200, kind: .count)])])
        XCTAssertEqual(usage.lineTitles, ["Credits": "Credits Used"])
    }

    func testAnUnlimitedPooledSeatShowsTheCountTitledCreditsUsed() throws {
        let usage = try map(#"{"entitlement":1500,"unlimited":true,"credits_used":42}"#)
        XCTAssertEqual(usage.lines, [.values(label: "Credits", values: [MetricValue(number: 42, kind: .count)])])
        XCTAssertEqual(usage.lineTitles, ["Credits": "Credits Used"])
    }

    func testAnAllowanceWithNoRemainingShowsCreditsUsedAsAShare() throws {
        let usage = try map(#"{"entitlement":1500,"credits_used":300}"#)
        guard case .progress("Credits", let used, 100, .percent, let resetsAt, let periodMs)? = usage.lines.first else {
            return XCTFail("expected a Credits meter")
        }
        XCTAssertEqual(used, 20, accuracy: 0.0001)
        XCTAssertEqual(resetsAt, CairnISO8601.utcDay(from: "2026-12-01"))
        XCTAssertEqual(periodMs, MetricPeriod.monthMs)
        XCTAssertTrue(usage.lineTitles.isEmpty)
    }

    func testCreditsPastTheAllowanceReadAsFull() throws {
        let usage = try map(#"{"entitlement":1500,"credits_used":1800}"#)
        guard case .progress("Credits", let used, _, _, _, _)? = usage.lines.first else { return XCTFail("expected a Credits meter") }
        XCTAssertEqual(used, 100)
    }

    func testTheRemainingAllowanceStillWinsWhenGitHubSendsIt() throws {
        let usage = try map(#"{"entitlement":7000,"remaining":5250,"credits_used":1750}"#)
        guard case .progress("Credits", let used, _, _, _, _)? = usage.lines.first else { return XCTFail("expected a Credits meter") }
        XCTAssertEqual(used, 25, accuracy: 0.0001)
        XCTAssertTrue(usage.lineTitles.isEmpty)
    }

    func testNoCreditsUsedLeavesTheCardEmpty() throws {
        XCTAssertEqual(try map(#"{"entitlement":0,"remaining":0,"credits_used":0}"#).lines, [])
        XCTAssertEqual(try map(#"{"entitlement":0,"remaining":0}"#).lines, [])
    }

    func testTheOldPremiumShapeStillReadsAsAMeter() throws {
        let usage = try map(#"{"entitlement":300,"remaining":240,"percent_remaining":80}"#, chat: #"{"unlimited":true}"#)
        guard case .progress("Credits", let used, _, _, _, _)? = usage.lines.first else { return XCTFail("expected a Credits meter") }
        XCTAssertEqual(used, 20, accuracy: 0.0001)
        XCTAssertEqual(usage.lines.count, 1)
    }

    func testTheShapeLineNamesKeysButNoValues() throws {
        let body = try XCTUnwrap(ProviderParse.jsonObject(Data(#"""
        {"login":"octocat","token_based_billing":true,"analytics_tracking_id":"abc123","private@example.com":"secret",
         "quota_snapshots":{"premium_interactions":{"entitlement":0,"credits_used":200,"unlimited":false,"opaqueToken123456789":true}}}
        """#.utf8)))
        let shape = CopilotUsageMapper.shapeDescription(body)
        XCTAssertEqual(shape, "token_based_billing=true top=[analytics_tracking_id,login,quota_snapshots,token_based_billing] "
            + "quota_snapshots=[premium_interactions] premium_interactions=[credits_used,entitlement,unlimited] "
            + "unlimited=false entitlement=zero")
        for value in ["octocat", "abc123", "200", "private@example.com", "opaqueToken123456789"] { XCTAssertFalse(shape.contains(value), value) }
    }
}
