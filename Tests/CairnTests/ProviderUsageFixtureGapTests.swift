import XCTest
@testable import Cairn

/// The fixture cases `ProviderUsageFixtureTests` and the providers' own suites were missing: a
/// window fully used, a body that is not the provider's usage payload, and a rate limited read
/// carrying Retry-After. Every case answers through the mapper or the runtime the user's refresh
/// drives, against fixed bodies; no provider host is called.
///
/// Sign-in-expired cases live in `UnauthorizedUsageReadTests`, `ProviderErrorBoundaryTests`,
/// `CursorTokenRefreshTests`, and each provider's own suite.

// MARK: - Devin

@MainActor
final class DevinUsageFixtureTests: XCTestCase {
    func testARateLimitedUsageReadWaitsOnlyAsLongAsDevinAsks() async throws {
        let account = Account(kind: .devin, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1)
    }
}

// MARK: - Grok

final class GrokUsageFixtureTests: XCTestCase {
    private func config(_ body: String, status: Int = 200, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(statusCode: status, headers: headers, body: Data(body.utf8))
    }

    func testAWeeklyWindowFullyUsedReadsAtOneHundredPercent() throws {
        let mapped = try GrokUsageMapper.mapCreditsConfig(config(
            #"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-07-03T04:01:09Z","end":"2026-07-10T04:01:09Z"},"creditUsagePercent":100}}"#
        ))
        guard case .progress("Weekly limit", let used, 100, .percent, let resetsAt, let periodMs)? = mapped.lines.first else {
            return XCTFail("expected a Weekly limit meter, got \(mapped.lines)")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-07-10T04:01:09Z"))
        XCTAssertEqual(periodMs, 7 * 24 * 60 * 60 * 1000)
    }

    func testARateLimitedCreditsReadWaitsOnlyAsLongAsGrokAsks() {
        let response = config(#"{"config":{}}"#, status: 429, headers: ["retry-after": "120"])
        XCTAssertThrowsError(try GrokUsageMapper.mapCreditsConfig(response)) { error in
            XCTAssertEqual(error as? ProviderError, .rateLimited(retryAfter: 120))
        }
    }
}

// MARK: - Muse Code

final class MuseUsageFixtureTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testWindowsFullyUsedReadAtOneHundredPercent() throws {
        let account = MuseAccount(
            isSubscribed: true,
            plan: "Power Usage",
            email: nil,
            usage: .init(
                window: .init(usedPercent: 100, resetsAt: now.addingTimeInterval(3_600)),
                weekly: .init(usedPercent: 100, resetsAt: now.addingTimeInterval(86_400))
            )
        )
        let usage = try MuseUsageMapper.map(account, lastKnown: [], now: now)
        XCTAssertEqual(usage.lines.map(\.label), ["Session", "Weekly"])
        for line in usage.lines {
            guard case .progress(_, let used, 100, .percent, _, let periodMs) = line else {
                return XCTFail("expected a fully used meter, got \(line)")
            }
            XCTAssertEqual(used, 100)
            XCTAssertNotNil(periodMs)
        }
    }

    func testABodyThatIsNotTheKeyResponseIsAnInvalidResponse() async throws {
        let client = MuseUsageClient(http: RoutingHTTPClient { _ in .json("<html>edge error</html>") })
        do {
            _ = try await client.account(token: "token")
            XCTFail("a body that is not the key response read as an account")
        } catch {
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }
}

// MARK: - Ollama

@MainActor
final class OllamaUsageFixtureTests: XCTestCase {
    private let exhaustedBalance = #"""
    {"included":{"balance_usd":0,"allowance_usd":100,
     "period":{"from":"2026-09-15T09:30:00Z","until":"2026-10-15T09:30:00Z"}}}
    """#

    func testAZeroBalanceReadsTheAllowanceFullySpent() throws {
        let lines = try OllamaUsageMapper.balanceLines(Data(exhaustedBalance.utf8))
        guard case .progress("Monthly", let used, let limit, let format, let resetsAt, let periodMs)? = lines.first else {
            return XCTFail("expected a Monthly meter, got \(lines)")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(limit, 100)
        XCTAssertEqual(format, .dollars)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-10-15T09:30:00Z"))
        XCTAssertEqual(periodMs, 30 * 24 * 60 * 60 * 1000)
    }

    func testARateLimitedBalanceReadWaitsOnlyAsLongAsOllamaAsks() async throws {
        let account = Account(kind: .ollama, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("key"), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1, "the history read is never reached")
    }
}

// MARK: - OpenCode

@MainActor
final class OpenCodeUsageFixtureTests: XCTestCase {
    private let fullyUsed = #"""
    {"usage":{"rolling":{"status":"ok","percent":100,"resetsAt":"2026-07-12T13:30:00.662Z"},
     "weekly":{"status":"ok","percent":100,"resetsAt":"2026-07-13T00:00:00.662Z"},
     "monthly":{"status":"ok","percent":100,"resetsAt":"2026-08-04T11:18:32.662Z"}}}
    """#

    func testWindowsFullyUsedReadAtOneHundredPercent() throws {
        let lines = try OpenCodeUsageMapper.meterLines(.json(fullyUsed))
        XCTAssertEqual(lines.map(\.label), ["Session", "Weekly", "Monthly"])
        for line in lines {
            guard case .progress(_, let used, 100, .percent, .some, .some) = line else {
                return XCTFail("expected a fully used meter with its reset, got \(line)")
            }
            XCTAssertEqual(used, 100)
        }
    }

    func testARateLimitedUsageReadWaitsOnlyAsLongAsOpenCodeAsks() async throws {
        let account = Account(kind: .opencodeGo, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("key"), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1)
    }
}

// MARK: - OpenRouter

@MainActor
final class OpenRouterUsageFixtureTests: XCTestCase {
    private let thursday = ISO8601DateFormatter().date(from: "2026-10-29T11:00:00Z")!

    private func key(_ fields: String) throws -> OpenRouterKey {
        try OpenRouterUsageMapper.key(
            Data((#"{"data":{"is_management_key":false,"usage_daily":0,"usage_weekly":0,"usage_monthly":0,"# + fields + #"}}"#).utf8),
            now: thursday
        )
    }

    /// A key with nothing left of its limit reads fully spent, a filled window rather than missing data.
    func testAKeyLimitFullySpentReadsAtTheLimitWithoutAReset() throws {
        let key = try key(#""limit":10,"limit_remaining":0,"limit_reset":null"#)
        XCTAssertEqual(key.lines.first { $0.label == "Key Limit" }, .progress(
            label: "Key Limit", used: 10, limit: 10, format: .dollars, resetsAt: nil, periodDurationMs: nil
        ))
    }

    func testARateLimitedKeyReadWaitsOnlyAsLongAsOpenRouterAsks() async throws {
        let account = Account(kind: .openrouter, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("key"), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1, "the key read fails before credits, keys or activity")
    }
}

// MARK: - Z.ai

@MainActor
final class ZAIUsageFixtureTests: XCTestCase {
    func testAWindowFullyUsedReadsAtOneHundredPercentWithItsReset() throws {
        let quota = #"""
        {"code":200,"msg":"ok","data":{"limits":[
          {"type":"CREDIT_LIMIT","unit":3,"number":5,"percentage":100,"nextResetTime":1782724971179}
        ],"level":"pro"},"success":true}
        """#
        let usage = try ZAIUsageMapper.map(quotaBody: Data(quota.utf8), subscriptionBody: nil)
        guard case .progress("Session", let used, let limit, let format, let resetsAt, let periodMs)? = usage.lines.first else {
            return XCTFail("expected a Session meter, got \(usage.lines)")
        }
        XCTAssertEqual(used, 100)
        XCTAssertEqual(limit, 100)
        XCTAssertEqual(format, .percent)
        XCTAssertEqual(resetsAt, Date(timeIntervalSince1970: 1_782_724_971_179.0 / 1000))
        XCTAssertEqual(periodMs, 5 * 60 * 60 * 1000)
    }

    func testARateLimitedQuotaReadWaitsOnlyAsLongAsZaiAsks() async throws {
        let account = Account(kind: .zai, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("key"), for: account.id)
        let http = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "90"], body: Data()) }
        let result = await AccountProviderRuntime(account: account, vault: vault, http: http).refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 90))
        XCTAssertEqual(http.requests.count, 1, "the quota read fails before the subscription or resets")
    }
}
