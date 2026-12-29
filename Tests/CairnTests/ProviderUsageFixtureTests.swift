import XCTest
@testable import Cairn

// MARK: - Claude

final class ClaudeUsageMapperFixtureTests: XCTestCase {
    private let resetAt = "2099-06-15T18:00:00.000Z"

    private func map(_ body: String) throws -> [MetricLine] {
        try ClaudeUsageMapper.mapUsageResponse(.json(body))
    }

    func testAFullUtilizationWindowMapsToOneHundredPercentWithReset() throws {
        let lines = try map(#"{"five_hour":{"utilization":100,"resets_at":"\#(resetAt)"}}"#)
        guard case .progress("Session", let used, 100, .percent, let resetsAt, let periodMs)? = lines.first else {
            return XCTFail("expected a Session meter at 100%")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: resetAt))
        XCTAssertEqual(periodMs, MetricPeriod.sessionMs)
    }

    func testPartialUsageBodyKeepsWeeklyWhenSessionIsAbsent() throws {
        let lines = try map(#"{"seven_day":{"utilization":88.5,"resets_at":"\#(resetAt)"}}"#)
        XCTAssertEqual(lines.map(\.label), ["Weekly"])
        guard case .progress("Weekly", let used, 100, .percent, _, let periodMs) = lines[0] else {
            return XCTFail("expected Weekly")
        }
        XCTAssertEqual(used, 88.5)
        XCTAssertEqual(periodMs, MetricPeriod.weekMs)
    }

    func testHTTPAuthAndServerErrorsSurfaceFromTheUsageBody() {
        for (status, expected) in [
            (401, ProviderError.signInExpired(.claude)),
            (403, ProviderError.signInExpired(.claude)),
            (429, ProviderError.rateLimited(retryAfter: nil)),
            (503, ProviderError.requestFailed(503))
        ] {
            XCTAssertThrowsError(
                try ClaudeUsageMapper.mapUsageResponse(
                    HTTPResponse(statusCode: status, headers: [:], body: Data(#"{"five_hour":{"utilization":1}}"#.utf8))
                )
            ) { error in
                guard let actual = error as? ProviderError else {
                    return XCTFail("HTTP \(status): expected \(expected), got \(error)")
                }
                if actual == expected { return }
                if case (.rateLimited, .rateLimited) = (actual, expected) { return }
                XCTFail("HTTP \(status): expected \(expected), got \(error)")
            }
        }
    }

    func testARateLimitedUsageReadWaitsOnlyAsLongAsClaudeAsks() {
        let response = HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data())
        XCTAssertThrowsError(try ClaudeUsageMapper.mapUsageResponse(response)) { error in
            XCTAssertEqual(error as? ProviderError, .rateLimited(retryAfter: 90))
        }
    }

    func testMalformedUsageJSONIsAnInvalidResponse() {
        XCTAssertThrowsError(try map("not-json")) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
        XCTAssertEqual(try map(#"{"five_hour":{"utilization":"lots"}}"#), [], "non-numeric utilization is ignored")
    }
}

// MARK: - Codex

final class CodexUsageMapperFixtureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testExhaustedWeeklyWindowReportsOneHundredPercentAndResetTime() throws {
        let body = #"""
        {"rate_limit":{"primary_window":{"used_percent":100,"limit_window_seconds":604800,"reset_after_seconds":3600}}}
        """#
        let mapped = try CodexUsageMapper.mapUsageResponse(
            HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8)), now: now
        )
        guard case .progress("Weekly", let used, 100, .percent, let resetsAt, let periodMs)? = mapped.lines.first else {
            return XCTFail("expected Weekly at 100%")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(resetsAt, now.addingTimeInterval(3600))
        XCTAssertEqual(periodMs, MetricPeriod.weekMs)
    }

    func testCreditsBalanceFormatsCentsAtFourCentsEach() throws {
        let body = #"{"credits":{"has_credits":true,"balance":"821"},"rate_limit":{}}"#
        let mapped = try CodexUsageMapper.mapUsageResponse(
            HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        )
        guard case .values("Credits", let values, _)? = mapped.lines.first(where: { $0.label == "Credits" }) else {
            return XCTFail("expected Credits row")
        }
        XCTAssertEqual(values.first(where: { $0.kind == .count })?.number, 821)
        XCTAssertEqual(values.first(where: { $0.kind == .dollars })?.number, 821 * 0.04)
    }

    func testHTTPFailuresOnTheUsageReadPropagate() {
        for (status, expected) in [
            (401, ProviderError.signInExpired(.codex)),
            (403, ProviderError.signInExpired(.codex)),
            (429, ProviderError.rateLimited(retryAfter: nil)),
            (500, ProviderError.requestFailed(500))
        ] {
            XCTAssertThrowsError(
                try CodexUsageMapper.mapUsageResponse(
                    HTTPResponse(statusCode: status, headers: [:], body: Data(#"{"rate_limit":{}}"#.utf8))
                )
            ) { error in
                guard let actual = error as? ProviderError else {
                    return XCTFail("HTTP \(status): expected \(expected), got \(error)")
                }
                if actual == expected { return }
                if case (.rateLimited, .rateLimited) = (actual, expected) { return }
                XCTFail("HTTP \(status): expected \(expected), got \(error)")
            }
        }
    }

    func testMalformedUsageBodyIsAnInvalidResponse() {
        XCTAssertThrowsError(try CodexUsageMapper.mapUsageResponse(.json("<html>gateway</html>"))) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }

    func testARateLimitedUsageReadWaitsOnlyAsLongAsCodexAsks() {
        let response = HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data())
        XCTAssertThrowsError(try CodexUsageMapper.mapUsageResponse(response)) { error in
            XCTAssertEqual(error as? ProviderError, .rateLimited(retryAfter: 90))
        }
    }
}

// MARK: - Copilot

final class CopilotUsageFixtureTests: XCTestCase {
  private static let resetDate = "2026-12-01"
    private func map(_ premium: String, extra: String = "") throws -> ProviderUsage {
        try CopilotUsageMapper.map(body: XCTUnwrap(ProviderParse.jsonObject(Data(#"""
        {"copilot_plan":"individual","quota_reset_date":"\#(Self.resetDate)",
         "quota_snapshots":{"premium_interactions":\#(premium)}\#(extra)}
        """#.utf8))))
    }

    func testExhaustedPremiumInteractionsReadAtOneHundredPercent() throws {
        let usage = try map(#"{"entitlement":300,"remaining":0,"percent_remaining":0,"overage_permitted":false}"#)
        guard case .progress("Credits", let used, 100, .percent, let resetsAt, let periodMs)? = usage.lines.first else {
            return XCTFail("expected Credits meter")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(resetsAt, Self.monthStart(Self.resetDate))
        XCTAssertEqual(periodMs, MetricPeriod.monthMs)
    }

    func testPartialSnapshotFallsBackToRemainingOverEntitlement() throws {
        let usage = try map(#"{"entitlement":50,"remaining":10}"#)
        guard case .progress("Credits", let used, 100, .percent, _, _)? = usage.lines.first else {
            return XCTFail("expected Credits meter")
        }
        XCTAssertEqual(used, 80)
    }

    @MainActor
    func testAnUnauthorizedSeatReadIsTheExpiredSignIn() async throws {
        let account = Account(kind: .copilot, label: "robin")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let http = RoutingHTTPClient { _ in .json("{}", status: 401) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.signInExpired(.copilot).localizedDescription)
    }

    @MainActor
    func testARateLimitedSeatReadSurfacesRetryAfter() async throws {
        let account = Account(kind: .copilot, label: "robin")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let http = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data())
        }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
    }

    @MainActor
    func testAServerErrorOnTheSeatReadNamesItsStatus() async throws {
        let account = Account(kind: .copilot, label: "robin")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let http = RoutingHTTPClient { _ in .json("<html>", status: 502) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.requestFailed(502).localizedDescription)
    }

    @MainActor
    func testASeatReadThatIsNotJSONIsAnInvalidResponse() async throws {
        let account = Account(kind: .copilot, label: "robin")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let http = RoutingHTTPClient { _ in .json("<html>bad gateway</html>") }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.invalidResponse.localizedDescription)
    }
    private static func monthStart(_ iso: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: iso)
    }
}

// MARK: - Cursor

final class CursorUsageMapperFixtureTests: XCTestCase {
    /// Far enough out that the runtime never trades the token for a fresh one before reading usage.
    private static let farFutureExpiry = Date(timeIntervalSince1970: 4_000_000_000)

    private func mapUsage(_ planUsage: String) throws -> [MetricLine] {
        let usage = try XCTUnwrap(ProviderParse.jsonObject(Data(#"""
        {"billingCycleEnd":"1764547200000","billingCycleStart":"1761955200000","enabled":true,
         "planUsage":{\#(planUsage)}}
        """#.utf8)))
        return try CursorUsageMapper.mapUsage(usage: usage, planName: "Pro", creditGrants: nil, stripeBalanceCents: 0).lines
    }

    func testPoolsAtOneHundredPercentMapWithoutCrashing() throws {
        let lines = try mapUsage(#""apiPercentUsed":100,"autoPercentUsed":100,"totalPercentUsed":100,"limit":2000,"totalSpend":2000"#)
        let percents = lines.compactMap { line -> (String, Double)? in
            guard case .progress(let label, let used, 100, .percent, _, _) = line else { return nil }
            return (label, used)
        }
        XCTAssertEqual(Set(percents.map(\.0)), ["Total usage", "Cursor Models", "Other Models"])
        XCTAssertTrue(percents.allSatisfy { $0.1 == 100 })
    }

    func testPartialPlanUsageStillShowsTotalWhenOnlyTotalPercentIsPresent() throws {
        let lines = try mapUsage(#""totalPercentUsed":42"#)
        XCTAssertEqual(lines.map(\.label), ["Total usage"])
        guard case .progress("Total usage", 42, 100, .percent, _, _) = lines[0] else {
            return XCTFail("expected Total usage")
        }
    }

    func testSpendLimitFormatsIndividualRemainingAsExtraUsageDollars() throws {
        let usage = try XCTUnwrap(ProviderParse.jsonObject(Data(#"""
        {"billingCycleEnd":"1764547200000","billingCycleStart":"1761955200000","enabled":true,
         "planUsage":{"apiPercentUsed":0,"autoPercentUsed":0,"totalPercentUsed":0},
         "spendLimitUsage":{"individualLimit":10000,"individualRemaining":2500,"limitType":"user"}}
        """#.utf8)))
        let lines = try CursorUsageMapper.mapUsage(usage: usage, planName: "Pro", creditGrants: nil, stripeBalanceCents: 0).lines
        guard case .progress("On-demand", let used, let limit, .dollars, _, _)? =
            lines.first(where: { $0.label == "On-demand" })
        else { return XCTFail("expected On-demand spend") }
        XCTAssertEqual(used, 75)
        XCTAssertEqual(limit, 100)
    }

    @MainActor
    func testAMalformedUsageBodyIsAnInvalidResponse() async throws {
        let account = Account(kind: .cursor, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token", refreshToken: "token", expiresAt: Self.farFutureExpiry)), for: account.id)
        let http = RoutingHTTPClient { _ in .json("<html>bad gateway</html>") }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.invalidResponse.localizedDescription)
        XCTAssertEqual(http.requests.count, 1, "the usage read fails before any secondary read")
    }

    @MainActor
    func testARateLimitedUsageReadWaitsOnlyAsLongAsCursorAsks() async throws {
        let account = Account(kind: .cursor, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token", refreshToken: "token", expiresAt: Self.farFutureExpiry)), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1, "the usage read fails before any secondary read")
    }
}

// MARK: - Antigravity

final class AntigravityExhaustedQuotaTests: XCTestCase {
    private func summary(fractions: [(String, Double)], reset: String = "2026-11-10T00:00:00Z") -> Data {
        let buckets = fractions.map { id, fraction in
            #""bucketId":"\#(id)","remainingFraction":\#(fraction),"resetTime":"\#(reset)""#
        }.joined(separator: "},{")
        return Data(#"{"groups":[{"displayName":"Gemini Models","buckets":[{\#(buckets)}]}]}"#.utf8)
    }

    func testZeroRemainingFractionMapsToOneHundredPercentUsed() throws {
        let lines = try XCTUnwrap(AntigravityUsageMapper.parseQuotaSummaries([
            summary(fractions: [("gemini-5h", 0), ("gemini-weekly", 0.25)])
        ]))
        guard case .progress("Session", let sessionUsed, 100, .percent, _, _) = lines[0] else {
            return XCTFail("expected Session")
        }
        XCTAssertEqual(sessionUsed, 100)
        guard case .progress("Weekly", let weeklyUsed, 100, .percent, _, _) = lines[1] else {
            return XCTFail("expected Weekly")
        }
        XCTAssertEqual(weeklyUsed, 75)
    }
}
