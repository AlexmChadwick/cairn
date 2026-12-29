import XCTest
@testable import Cairn

final class HeaderSafetyTests: XCTestCase {
    func testCopilotPersonalUsageSendsUpstreamHeaders() async throws {
        let http = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"plan":"individual"}"#.utf8))
        }
        let client = CopilotUsageClient(http: http)
        _ = try await client.fetchUsage(token: "test-token", domain: .github)

        let request = try XCTUnwrap(http.requests.first)
        XCTAssertEqual(request.headers["User-Agent"], "GitHubCopilotChat/0.26.7")
        XCTAssertEqual(request.headers["Editor-Version"], "vscode/1.96.2")
        XCTAssertEqual(request.headers["Editor-Plugin-Version"], "copilot-chat/0.26.7")
        XCTAssertEqual(request.headers["Authorization"], "token test-token")
    }

    func testCodexUsageAndResetCreditsSendUpstreamHeaders() async throws {
        let http = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"available_count":0,"credits":[]}"#.utf8))
        }
        let client = CodexUsageClient(http: http)
        _ = try await client.fetchUsage(accessToken: "test-token", accountID: "acc-1")
        _ = try await client.fetchReport("report", query: [], accessToken: "test-token", accountID: "acc-1")
        _ = try await client.fetchResetCredits(accessToken: "test-token", accountID: "acc-1")
        _ = try await client.consumeResetCredit(
            accessToken: "test-token", accountID: "acc-1", creditID: "credit-1", redeemRequestID: "request-1"
        )

        let requests = http.requests
        XCTAssertEqual(requests.map(\.url.path), [
            "/backend-api/wham/usage",
            "/backend-api/wham/report",
            "/backend-api/wham/rate-limit-reset-credits",
            "/backend-api/wham/rate-limit-reset-credits/consume"
        ])
        XCTAssertEqual(requests.map(\.method), ["GET", "GET", "GET", "POST"])
        for request in requests {
            XCTAssertEqual(request.headers["User-Agent"], "OpenUsage", request.url.path)
            XCTAssertEqual(request.headers["ChatGPT-Account-Id"], "acc-1", request.url.path)
        }
        for request in requests.prefix(2) {
            XCTAssertNil(request.headers["originator"], request.url.path)
            XCTAssertNil(request.headers["OpenAI-Beta"], request.url.path)
        }
        for request in requests.dropFirst(2) {
            XCTAssertEqual(request.headers["originator"], "Codex Desktop", request.url.path)
            XCTAssertEqual(request.headers["OpenAI-Beta"], "codex-1", request.url.path)
        }
    }

    func testGrokSettingsAndBillingSendUpstreamHeaders() async throws {
        let http = RoutingHTTPClient { _ in .json("{}") }
        let client = GrokUsageClient(httpClient: http)
        _ = try await client.fetchSettings(accessToken: "test-token")
        _ = try await client.fetchCreditsConfig(accessToken: "test-token")

        XCTAssertEqual(http.requests.map(\.url), [GrokUsageClient.settingsURL, GrokUsageClient.creditsConfigURL])
        for request in http.requests {
            XCTAssertEqual(request.headers["User-Agent"], "OpenUsage", request.url.path)
            XCTAssertEqual(request.headers["X-XAI-Token-Auth"], "xai-grok-cli", request.url.path)
        }
    }
}
