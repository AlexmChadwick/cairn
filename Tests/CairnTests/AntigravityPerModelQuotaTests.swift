import XCTest
@testable import Cairn

/// Google's quota summary since late November 2026: one bucket per model and effort instead of the
/// four pooled `gemini-5h` / `gemini-weekly` / `3p-5h` / `3p-weekly` buckets.
final class AntigravityPerModelQuotaTests: XCTestCase {
    private func summary(_ buckets: String, groupName: String = "All Models") -> Data {
        Data(#"{"response":{"groups":[{"displayName":"\#(groupName)","buckets":[\#(buckets)]}]}}"#.utf8)
    }

    private func rows(_ data: Data) -> [(label: String, used: Double, resetsAt: Date?, periodMs: Int?)]? {
        AntigravityUsageMapper.parseQuotaSummaries([data])?.compactMap { line in
            guard case .progress(let label, let used, _, _, let resetsAt, let periodMs) = line else { return nil }
            return (label, used, resetsAt, periodMs)
        }
    }

    /// The ids Alex's Google AI Pro account reported, with Google's `window` field on each bucket.
    private let windowedFixture = #"""
    {"bucketId":"gemini-3.8-flash-high","window":"5h","remainingFraction":0.9,"resetTime":"2026-11-28T15:00:00Z"},
    {"bucketId":"gemini-3.8-flash-medium","window":"5h","remainingFraction":0.6,"resetTime":"2026-11-28T16:00:00Z"},
    {"bucketId":"gemini-3.8-flash-low","window":"weekly","remainingFraction":0.8,"resetTime":"2026-12-02T00:00:00Z"},
    {"bucketId":"claude-sonnet-4-6","window":"5h","remainingFraction":0.7,"resetTime":"2026-11-28T14:00:00Z"},
    {"bucketId":"claude-opus-4-6-thinking","window":"5h","remainingFraction":0.25,"resetTime":"2026-11-28T17:00:00Z"},
    {"bucketId":"gpt-oss-120b-medium","window":"weekly","remainingFraction":0.5,"resetTime":"2026-12-03T00:00:00Z"}
    """#

    func testPerModelBucketsFillEachPoolWithItsMostConstrainedModel() throws {
        let lines = try XCTUnwrap(rows(summary(windowedFixture)))
        XCTAssertEqual(lines.map(\.label), ["Session", "Weekly", "Claude", "Claude Weekly"])
        XCTAssertEqual(lines.map(\.used), [40, 20, 75, 50])
        XCTAssertEqual(lines.map(\.periodMs), [MetricPeriod.sessionMs, MetricPeriod.weekMs, MetricPeriod.sessionMs, MetricPeriod.weekMs])
        XCTAssertEqual(lines[0].resetsAt, CairnISO8601.date(from: "2026-11-28T16:00:00Z"), "the reset of the tightest model")
        XCTAssertEqual(lines[2].resetsAt, CairnISO8601.date(from: "2026-11-28T17:00:00Z"))
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(summary(windowedFixture)))
    }

    func testBucketsWithNoWindowShowOnePeriodlessRowPerPool() throws {
        let buckets = #"""
        {"bucketId":"gemini-3.8-flash-high","remainingFraction":1},
        {"bucketId":"gemini-3.8-flash-medium","remainingFraction":0.3},
        {"bucketId":"claude-sonnet-4-6","remainingFraction":0.8,"resetTime":"2026-11-29T00:00:00Z"},
        {"bucketId":"gpt-oss-120b-medium","remainingFraction":1}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets)))
        XCTAssertEqual(lines.map(\.label), ["Weekly", "Claude Weekly"], "rows titled Gemini and Claude, with no 5-hour guess")
        XCTAssertEqual(lines.map(\.used), [70, 20])
        XCTAssertEqual(lines.map(\.periodMs), [nil, nil], "no period is invented for a window Google didn't name")
        XCTAssertEqual(lines[1].resetsAt, CairnISO8601.date(from: "2026-11-29T00:00:00Z"))
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(summary(buckets)))
    }

    /// All six ids Alex's beta.7 log skipped, with no window, as Google sent them.
    @MainActor
    func testAlexsSixWindowlessIDsShowAGeminiRowAndAClaudeRow() throws {
        let buckets = #"""
        {"bucketId":"gemini-3.8-flash-high","remainingFraction":1},
        {"bucketId":"gemini-3.8-flash-medium","remainingFraction":0.6,"resetTime":"2026-11-30T00:00:00Z"},
        {"bucketId":"gemini-3.8-flash-low","remainingFraction":0.35,"resetTime":"2026-12-01T00:00:00Z"},
        {"bucketId":"claude-sonnet-4-6","remainingFraction":0.9},
        {"bucketId":"claude-opus-4-6-thinking","remainingFraction":0.2,"resetTime":"2026-11-29T20:00:00Z"},
        {"bucketId":"gpt-oss-120b-medium","remainingFraction":0.5}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets)))
        XCTAssertEqual(lines.map(\.label), ["Weekly", "Claude Weekly"])
        XCTAssertEqual(lines.map(\.used), [65, 80], "each pool's most constrained model")
        XCTAssertEqual(lines.map(\.periodMs), [nil, nil])
        XCTAssertEqual(lines.map(\.resetsAt), [CairnISO8601.date(from: "2026-12-01T00:00:00Z"), CairnISO8601.date(from: "2026-11-29T20:00:00Z")])
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(summary(buckets)))

        let titles = Dictionary(uniqueKeysWithValues: AccountProviderRuntime.widgetDescriptors(
            for: Account(kind: .antigravity, label: "Google Account")
        ).map { ($0.metricLabel, $0.sample.title) })
        XCTAssertEqual(lines.map { titles[$0.label] }, ["Gemini", "Claude"], "the popover titles of the two rows")
    }

    func testPooledIDsNextToPerModelIDsReadExactlyAsThePooledOnesAlone() throws {
        let pooled = #"""
        {"bucketId":"gemini-5h","window":"5h","remainingFraction":0.8,"resetTime":"2026-11-28T15:00:00Z"},
        {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.7},
        {"bucketId":"3p-5h","window":"5h","remainingFraction":0.6},
        {"bucketId":"3p-weekly","window":"weekly","remainingFraction":0.5}
        """#
        let perModel = #"""
        {"bucketId":"gemini-3.8-flash-low","window":"5h","remainingFraction":0.1},
        {"bucketId":"gemini-3.8-flash-high","remainingFraction":0},
        {"bucketId":"claude-opus-4-6-thinking","window":"weekly","remainingFraction":0.05},
        {"bucketId":"gpt-oss-120b-medium","remainingFraction":0}
        """#
        let alone = try XCTUnwrap(AntigravityUsageMapper.parseQuotaSummaries([summary(pooled)]))
        let mixed = try XCTUnwrap(AntigravityUsageMapper.parseQuotaSummaries([summary(perModel + "," + pooled)]))
        XCTAssertEqual(mixed, alone)
        XCTAssertEqual(mixed.count, 4)
    }

    func testAWindowlessModelDoesNotJoinAPoolThatHasWindowedRows() throws {
        let buckets = #"""
        {"bucketId":"claude-sonnet-4-6","window":"weekly","remainingFraction":0.9},
        {"bucketId":"claude-opus-4-6-thinking","remainingFraction":0.1}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets)))
        XCTAssertEqual(lines.map(\.label), ["Claude Weekly"])
        XCTAssertEqual(lines.map(\.used), [10])
        XCTAssertEqual(lines[0].periodMs, MetricPeriod.weekMs)
    }

    func testAPooledBucketWinsItsRowOverPerModelBuckets() throws {
        let buckets = #"""
        {"bucketId":"gemini-5h","remainingFraction":0.9},
        {"bucketId":"gemini-3.8-flash-high","window":"5h","remainingFraction":0.1},
        {"bucketId":"claude-sonnet-4-6","window":"5h","remainingFraction":0.4}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets)))
        XCTAssertEqual(lines.map(\.label), ["Session", "Claude"])
        XCTAssertEqual(lines.map(\.used), [10, 60])
    }

    func testDisabledAndUnusableModelsAreLeftOut() throws {
        let buckets = #"""
        {"bucketId":"gemini-3.8-flash-high","window":"5h","remainingFraction":0,"disabled":true},
        {"bucketId":"gemini-3.8-flash-low","window":"5h","remainingFraction":5},
        {"bucketId":"gemini-3.8-flash-medium","window":"5h","remainingFraction":0.5},
        {"bucketId":"claude-sonnet-4-6","window":"5h"}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets)))
        XCTAssertEqual(lines.map(\.label), ["Session"])
        XCTAssertEqual(lines.map(\.used), [50])
    }

    func testPoolsComeFromTheIDPrefixThenTheGroupName() {
        typealias Pools = AntigravityQuotaPools
        XCTAssertEqual(Pools.pool(bucketID: "gemini-3.8-flash-high", groupName: "All Models"), .gemini)
        XCTAssertEqual(Pools.pool(bucketID: "claude-opus-4-6-thinking", groupName: "Gemini Models"), .thirdParty)
        XCTAssertEqual(Pools.pool(bucketID: "gpt-oss-120b-medium", groupName: nil), .thirdParty)
        XCTAssertEqual(Pools.pool(bucketID: "neon-xhigh", groupName: "Gemini Models"), .gemini)
        XCTAssertEqual(Pools.pool(bucketID: "neon-xhigh", groupName: "All Models"), .thirdParty)
    }

    func testWindowsReadGoogleSpellingsAndIDSuffixesOnly() {
        typealias Pools = AntigravityQuotaPools
        XCTAssertEqual(Pools.window("5h", bucketID: "x"), .session)
        XCTAssertEqual(Pools.window("weekly", bucketID: "x"), .weekly)
        XCTAssertEqual(Pools.window("WINDOW_WEEKLY", bucketID: "x"), .weekly)
        XCTAssertNil(Pools.window("daily", bucketID: "x-weekly"), "a stated window wins over the id")
        XCTAssertNil(Pools.window("15h", bucketID: "x"))
        XCTAssertEqual(Pools.window(nil, bucketID: "gemini-argon-wtu-weekly"), .weekly)
        XCTAssertEqual(Pools.window("", bucketID: "foo-5h"), .session)
        XCTAssertNil(Pools.window(nil, bucketID: "claude-sonnet-4-6"))
    }

    func testTheOldPooledShapeStillReadsTheSame() throws {
        let buckets = #"""
        {"bucketId":"gemini-5h","window":"5h","remainingFraction":0.8,"resetTime":"2026-11-28T15:00:00Z"},
        {"bucketId":"gemini-weekly","window":"weekly","remainingFraction":0.7},
        {"bucketId":"3p-5h","window":"5h","remainingFraction":0.6},
        {"bucketId":"3p-weekly","window":"weekly","remainingFraction":0.5}
        """#
        let lines = try XCTUnwrap(rows(summary(buckets, groupName: "Gemini Models")))
        XCTAssertEqual(lines.map(\.label), ["Session", "Weekly", "Claude", "Claude Weekly"])
        XCTAssertEqual(lines.map(\.used), [20, 30, 40, 50])
        XCTAssertEqual(lines[0].resetsAt, CairnISO8601.date(from: "2026-11-28T15:00:00Z"))
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(summary(buckets)))
    }

    func testTheShapeLineUsesFixedCategories() throws {
        let groups = try JSONDecoder().decode(
            [QuotaSummaryGroup].self,
            from: Data(#"[{"displayName":"private@example.com","buckets":[{"bucketId":"claude-sonnet-4-6","window":"5h","remainingFraction":0.123,"resetTime":"2026-11-28T15:00:00Z","disabled":true},{"bucketId":"opaqueToken123456789","window":"private@example.com"}]}]"#.utf8)
        )
        let shape = AntigravityQuotaPools.shapeDescription(groups)
        XCTAssertEqual(shape, "1 groups: [third-party-model@session(disabled),third-party-model@unknown]")
        XCTAssertFalse(shape.contains("0.123"))
        XCTAssertFalse(shape.contains("2026"))
    }
}
