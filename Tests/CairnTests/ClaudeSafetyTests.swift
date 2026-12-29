import XCTest
@testable import Cairn

@MainActor
final class ClaudeSafetyTests: XCTestCase {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testUsageAndProfileSendUpstreamHeaders() async throws {
        let http = RoutingHTTPClient { _ in .json("{}") }
        let client = ClaudeUsageClient(httpClient: http)

        _ = try await client.fetchUsage(accessToken: "test-token")
        _ = try await client.fetchProfile(accessToken: "test-token")

        XCTAssertEqual(http.requests.map(\.url), [ClaudeUsageClient.usageURL, ClaudeUsageClient.profileURL])
        let usage = try XCTUnwrap(http.requests.first)
        let profile = try XCTUnwrap(http.requests.last)
        XCTAssertEqual(usage.headers["User-Agent"], "claude-cli/2.1.294 (external, cli)")
        XCTAssertNil(profile.headers["User-Agent"])
        for request in http.requests {
            XCTAssertEqual(request.headers["anthropic-beta"], "oauth-2025-04-20", request.url.path)
            XCTAssertEqual(request.headers["Authorization"], "Bearer test-token", request.url.path)
        }
    }

    func testResetGrantsAndClaimsKeepClaudeCodesUserAgent() async throws {
        let http = RoutingHTTPClient { _ in .json("{}") }
        let client = ClaudeUsageClient(httpClient: http)

        _ = try await client.fetchResetGrants(accessToken: "test-token")
        _ = try await client.claimResetGrant(
            accessToken: "test-token",
            organizationUUID: "00000000-0000-0000-0000-000000000000",
            grantID: "grant-1",
            requestID: "req-1"
        )

        XCTAssertEqual(http.requests.count, 2)
        XCTAssertEqual(http.requests[0].url, ClaudeUsageClient.resetGrantsURL)
        XCTAssertTrue(http.requests[1].url.path.hasSuffix("/reset_rate_limits"))
        for request in http.requests {
            XCTAssertEqual(request.headers["User-Agent"], "claude-cli/2.1.294 (external, cli)", request.url.path)
        }
    }

    func testTheSettingIsOffUntilTurnedOn() {
        let defaults = isolatedDefaults()
        XCTAssertFalse(ClaudeResetGrantsSetting.isEnabled(in: defaults))

        defaults.set(true, forKey: ClaudeResetGrantsSetting.key)
        XCTAssertTrue(ClaudeResetGrantsSetting.isEnabled(in: defaults))
    }

    func testWithTheSettingOffNoGrantsReadOrClaimIsSentAndNoRowShows() async throws {
        let clock = TestClock(Self.start)
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/api/oauth/profile": .json(#"{"organization":{"uuid":"00000000-0000-0000-0000-000000000000"}}"#)
            default: .json(#"{"five_hour":{"utilization":42,"resets_at":"2099-01-01T00:00:00.000Z"}}"#)
            }
        }
        let account = Account(kind: .claude, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token-a", refreshToken: "refresh-a")), for: account.id)
        let runtime = AccountProviderRuntime(account: account, vault: vault, http: http, now: { clock.now })
        runtime.readsClaudeResetGrants = { false }

        let snapshot = try await runtime.refresh().get()
        clock.set(Self.start.addingTimeInterval(RefreshSetting.interval / 2))
        let hourly = await runtime.refreshHourlyReads(of: snapshot) ?? snapshot
        runtime.forgetHourlyReads()
        let forced = try await runtime.refresh().get()
        let claim = await runtime.claimClaudeResetGrant(redeemRequestID: "redeem-1")

        XCTAssertFalse(http.requests.contains(where: \.isClaudeResetGrantsCheck), "a grants read went out with the setting off")
        XCTAssertFalse(http.requests.contains { $0.url.path.hasSuffix("/reset_rate_limits") }, "a claim went out with the setting off")
        XCTAssertEqual(claim, .noCredit)
        for lines in [snapshot.lines, hourly.lines, forced.lines] {
            XCTAssertNil(lines.first { $0.label == ClaudeResetGrantStatus.lineLabel })
        }
        XCTAssertFalse(runtime.resetClaimService { .skipped }?.isClaimable ?? true)
    }
}
