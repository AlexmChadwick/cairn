import XCTest
@testable import Cairn

/// Muse, Ollama, Kagi and OpenRouter payloads with impossible dates, negative amounts or no body.
/// Each degrades to no reset time, a floored value or a thrown invalid response.
final class MuseOllamaKagiOpenRouterParserEdgeTests: XCTestCase {
    private func museAccount(_ json: String) throws -> MuseAccount {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(MuseAccount.self, from: Data(json.utf8))
    }

    func testMuseFloorsNegativeUsageAndDropsAnImpossibleReset() throws {
        let account = try museAccount(#"""
        {"is_subs_active":true,"subs_tier_name":"Power","subs_usage":{
        "window":{"used_percent":-12,"resets_at":1e11},
        "weekly":{"used_percent":20,"resets_at":1794000000}}}
        """#)
        let usage = try MuseUsageMapper.map(account, lastKnown: [], now: Date(timeIntervalSince1970: 1_793_000_000))
        XCTAssertEqual(usage.lines, [
            .percent("Session", 0, periodMs: MetricPeriod.sessionMs),
            .percent("Weekly", 20, resetsAt: Date(timeIntervalSince1970: 1_794_000_000), periodMs: MetricPeriod.weekMs)
        ])
    }

    func testOllamaBoundsPercentsDatesAndAmounts() throws {
        let body = #"""
        {"included":{
        "session":{"remaining_percent":250,"resets_at":"1970-01-01T00:00:00Z"},
        "weekly":{"remaining_percent":-20,"resets_at":"9999-12-31T00:00:00Z"},
        "allowance_usd":20,"balance_usd":-5,
        "period":{"from":"1970-01-01T00:00:00Z","until":"1970-02-01T00:00:00Z"}},
        "purchased":{"balance_usd":-3}}
        """#
        let lines = try OllamaUsageMapper.balanceLines(Data(body.utf8))
        XCTAssertEqual(lines, [
            .percent("Session", 0),
            .percent("Weekly", 100),
            .progress(label: "Monthly", used: 20, limit: 20, format: .dollars, resetsAt: nil, periodDurationMs: nil),
            .values(label: "Purchased Credits", values: [MetricValue(number: 0, kind: .dollars)])
        ])
    }

    func testOllamaRejectsEmptyAndLinelessBodies() {
        for body in ["", "[]", "{}", #"{"included":{}}"#] {
            XCTAssertThrowsError(try OllamaUsageMapper.balanceLines(Data(body.utf8)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
        }
    }

    func testKagiDropsARenewalOutsideTheSupportedYears() {
        XCTAssertNil(KagiUsageMapper.utcDate(from: "1999-12-31"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2201-01-01"))
        XCTAssertNotNil(KagiUsageMapper.utcDate(from: "2026-12-01"))
    }

    func testKagiShowsTheCountWithoutAResetWhenTheRenewalIsImpossible() throws {
        let html = "<p>Total searches this period 3 / 300</p><p>Last payment was 1999-11-30</p><p>Next renewal is 1999-12-31</p>"
        let usage = try KagiUsageMapper.mapBilling(html)
        XCTAssertEqual(usage.lines, [
            .progress(
                label: KagiUsageMapper.searchesLabel, used: 3, limit: 300,
                format: .count(suffix: "searches"), resetsAt: nil, periodDurationMs: nil
            )
        ])
    }

    func testKagiRejectsAnEmptyPage() {
        XCTAssertThrowsError(try KagiUsageMapper.mapBilling(""))
    }

    func testOpenRouterFloorsNegativeSpendLimitsAndBalance() throws {
        let key = try OpenRouterUsageMapper.key(Data(#"""
        {"data":{"is_management_key":false,"usage_daily":-4,"usage_weekly":-1,"usage_monthly":-2,
        "limit":10,"limit_remaining":-3}}
        """#.utf8))
        guard case .standard(let spend) = key.kind else { return XCTFail("expected a standard key") }
        XCTAssertEqual(spend[.today]?[.spend], 0)
        XCTAssertEqual(spend[.thisMonth]?[.spend], 0)
        guard case .progress(_, let used, let limit, _, _, _)? = key.lines.first(where: { $0.label == "Key Limit" }) else {
            return XCTFail("expected a key limit row")
        }
        XCTAssertEqual(used, 10)
        XCTAssertEqual(limit, 10)

        let credits = try OpenRouterUsageMapper.creditsLines(Data(#"{"data":{"total_credits":5,"total_usage":9}}"#.utf8))
        XCTAssertEqual(credits, [.values(label: "Balance", values: [MetricValue(number: 0, kind: .dollars)])])
    }

    func testOpenRouterIgnoresANegativeKeyLimitAndRejectsNegativeActivity() throws {
        let key = try OpenRouterUsageMapper.key(Data(#"""
        {"data":{"is_management_key":false,"usage_daily":0,"usage_weekly":0,"usage_monthly":0,"limit":-5,"limit_remaining":1}}
        """#.utf8))
        XCTAssertNil(key.lines.first { $0.label == "Key Limit" })

        let activity = #"{"data":[{"date":"2026-10-29","model":"m","usage":-1,"prompt_tokens":1,"completion_tokens":1}]}"#
        XCTAssertNil(OpenRouterUsageMapper.activityDays(Data(activity.utf8)))
    }

    func testOpenRouterRejectsEmptyAndNonObjectBodies() {
        for body in ["", "[]", "{}"] {
            XCTAssertThrowsError(try OpenRouterUsageMapper.key(Data(body.utf8)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
            XCTAssertThrowsError(try OpenRouterUsageMapper.creditsLines(Data(body.utf8)), body) {
                XCTAssertEqual($0 as? ProviderError, .invalidResponse, body)
            }
        }
    }
}
