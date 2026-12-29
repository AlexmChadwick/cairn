import XCTest
@testable import Cairn

@MainActor
final class KagiProviderTests: XCTestCase {
    private static let now = ISO8601DateFormatter().date(from: "2026-11-09T12:00:00Z")!

    /// A Kagi account with a stored session token and a routing HTTP client whose calls are
    /// recorded, so every test can prove what the refresh did and did not send.
    private func kagi(handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse)
        throws -> (AccountProviderRuntime, RoutingHTTPClient) {
        let account = Account(kind: .kagi, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("sample-session-token"), for: account.id)
        let http = RoutingHTTPClient(handler: handler)
        return (AccountProviderRuntime(account: account, vault: vault, http: http, now: { Self.now }), http)
    }

    /// An account with no stored session link makes no request at all: the missing link is the
    /// failure, and nothing else is asked.
    func testNoStoredSessionLinkMakesNoHTTPRequest() async throws {
        let account = Account(kind: .kagi, label: "Work")
        let http = RoutingHTTPClient { _ in .json(KagiFixtures.starterNorwegianHTML) }
        let runtime = AccountProviderRuntime(account: account, vault: InMemoryCredentialVault(), http: http, now: { Self.now })

        let result = await runtime.refresh()

        XCTAssertEqual(
            result.failure?.message,
            "Kagi has no session link stored for this account. Replace it on the account’s page."
        )
        XCTAssertTrue(http.requests.isEmpty, "no stored session link must mean no HTTP call")
    }

    /// A blank stored token is treated as missing: nothing is sent to Kagi.
    func testAWhitespaceOnlySessionLinkMakesNoHTTPRequest() async throws {
        let account = Account(kind: .kagi, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey(" \n\t "), for: account.id)
        let http = RoutingHTTPClient { _ in .json(KagiFixtures.starterNorwegianHTML) }
        let runtime = AccountProviderRuntime(account: account, vault: vault, http: http, now: { Self.now })

        let result = await runtime.refresh()

        XCTAssertEqual(
            result.failure?.message,
            "Kagi has no session link stored for this account. Replace it on the account’s page."
        )
        XCTAssertTrue(http.requests.isEmpty, "a blank session link must mean no HTTP call")
    }

    /// A valid billing page reads the meters, and the one request is a GET of the billing page with
    /// the session link as Kagi's `kagi_session` cookie.
    func testAValidBillingPageReadsTheMetersWithOneGETCarryingTheSessionCookie() async throws {
        let (runtime, http) = try kagi { _ in .json(KagiFixtures.starterEnglishHTML) }

        let snapshot = try await runtime.readSnapshot(using: .apiKey("sample-session-token"))

        XCTAssertEqual(snapshot.lines, [
            .progress(label: "Searches", used: 3, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: KagiUsageMapper.utcDate(from: "2026-09-19"),
                      periodDurationMs: 31 * 24 * 60 * 60 * 1000),
            .progress(label: "Assistant", used: 8, limit: 300, format: .count(suffix: "interactions"),
                      resetsAt: KagiUsageMapper.utcDate(from: "2026-09-19"),
                      periodDurationMs: 31 * 24 * 60 * 60 * 1000),
            .values(label: "Account Balance", values: [MetricValue(number: 4.99, kind: .dollars)])
        ])
        XCTAssertEqual(snapshot.plan, "Starter")

        XCTAssertEqual(http.requests.count, 1)
        XCTAssertEqual(http.requests[0].method, "GET")
        XCTAssertEqual(http.requests[0].url.path(), "/settings/billing")
        XCTAssertEqual(http.requests[0].headers["Cookie"], "kagi_session=sample-session-token")
        XCTAssertEqual(http.requests[0].headers["Accept"], "text/html")
        XCTAssertNotNil(http.requests[0].isSignInRedirect, "a signed-out redirect must not be followed into OAuth")
    }

    /// Kagi refusing the session (HTTP 401 or 403) is the rejected session link, never a generic
    /// API-key refusal, and the advice is a fresh paste.
    func testAnUnauthorizedAnswerRejectsTheSessionLink() async throws {
        for status in [401, 403] {
            let (runtime, _) = try kagi { _ in .json("", status: status) }
            let result = await runtime.refresh()
            XCTAssertEqual(
                result.failure?.message,
                "Kagi rejected the session link or it has expired. Replace it on the account’s page.",
                "HTTP \(status)"
            )
        }
    }

    /// The redirect to Kagi's sign-in page that the browser client follows: the page it lands on
    /// reports the rejected session link, not an invalid response.
    func testASignedOutPageRejectsTheSessionLink() async throws {
        let (runtime, _) = try kagi { _ in .json(KagiFixtures.loggedOutHTML) }
        let result = await runtime.refresh()
        XCTAssertEqual(
            result.failure?.message,
            "Kagi rejected the session link or it has expired. Replace it on the account’s page."
        )
    }

    /// The redirect Kagi sends before any billing HTML: 302 Location `/signin`, then OAuth on
    /// account.kagi.com. Stopping there reports the expired session. One request, no follow-up.
    func testARedirectToSignInIsAnExpiredSession() async throws {
        let (runtime, http) = try kagi { _ in
            HTTPResponse(statusCode: 302, headers: ["location": "/signin"], body: Data())
        }
        let result = await runtime.refresh()
        XCTAssertEqual(
            result.failure?.message,
            "Kagi rejected the session link or it has expired. Replace it on the account’s page."
        )
        XCTAssertEqual(http.requests.count, 1)
        XCTAssertTrue(KagiSignIn.isSignedOut(HTTPResponse(
            statusCode: 302, headers: ["location": "https://account.kagi.com/loginname?requestId=sample"], body: Data()
        )))
        XCTAssertFalse(KagiSignIn.isSignedOut(HTTPResponse(
            statusCode: 302, headers: ["location": "/settings/billing/"], body: Data()
        )))
    }

    /// A client that already followed the chain lands on the account host. That is still signed out,
    /// even when the body happens to contain numbers.
    func testLandingOnTheAccountHostIsAnExpiredSession() async throws {
        let (runtime, _) = try kagi { _ in
            var response = HTTPResponse(statusCode: 200, headers: [:], body: Data(KagiFixtures.starterEnglishHTML.utf8))
            response.finalURL = URL(string: "https://account.kagi.com/loginname?requestId=sample")
            return response
        }
        let result = await runtime.refresh()
        XCTAssertEqual(
            result.failure?.message,
            "Kagi rejected the session link or it has expired. Replace it on the account’s page."
        )
    }

    /// A redirect that is not sign-in stays a request failure, so it is not reported as an expired link.
    func testANonSignInRedirectStaysARequestFailure() async throws {
        let (runtime, _) = try kagi { _ in
            HTTPResponse(statusCode: 302, headers: ["location": "/settings/billing/"], body: Data())
        }
        let result = await runtime.refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.requestFailed(302).localizedDescription)
    }

    /// 429, and a 403 that carries Retry-After, ask Cairn to wait. Neither asks for a new Session Link.
    func testARateLimitAsksCairnToWait() async throws {
        let cases: [(Int, String)] = [(429, "30"), (403, "15")]
        for (status, retry) in cases {
            let (runtime, _) = try kagi { _ in
                HTTPResponse(statusCode: status, headers: ["retry-after": retry], body: Data("Too many requests".utf8))
            }
            let result = await runtime.refresh()
            let wait = try XCTUnwrap(Double(retry))
            XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: wait), "HTTP \(status)")
            XCTAssertFalse(result.failure?.message.contains("session link") ?? true, "HTTP \(status)")
        }
    }

    /// Unlimited searches are the word Unlimited, with no meter. A zero sample limit must not draw
    /// an empty bar. The AI pool the page prints keeps its bar.
    func testUnlimitedSearchesAreTextAndNotAnEmptyBar() throws {
        let account = Account(kind: .kagi, label: "Work")
        let usage = try KagiUsageMapper.mapBilling(KagiFixtures.familyHTML)
        let provider = AccountProviderRuntime.provider(for: account)
        let snapshot = ProviderSnapshot(provider: provider, plan: usage.plan, lines: usage.lines, refreshedAt: Self.now)
        let runtime = StubRuntime(
            provider: provider,
            descriptors: AccountProviderRuntime.widgetDescriptors(for: account),
            snapshot: snapshot
        )
        let store = WidgetDataStore.forTesting([runtime], defaults: isolatedDefaults(), now: { Self.now })
        store.meterStyle = .used
        store.snapshots[provider.id] = snapshot

        let searches = try XCTUnwrap(runtime.widgetDescriptors.first { $0.metricLabel == "Searches" })
        XCTAssertEqual(store.data(for: searches).dashboardRow(now: Self.now).mark, .value("Unlimited"))

        let ai = try XCTUnwrap(runtime.widgetDescriptors.first { $0.metricLabel == "AI Usage" })
        guard case .bar(let fill, _, let value, _, _) = store.data(for: ai).dashboardRow(now: Self.now).mark else {
            return XCTFail("the AI pool should keep its bar")
        }
        XCTAssertEqual(value, "$4.50")
        XCTAssertEqual(fill, 4.50 / 20, accuracy: 0.001)
    }

    /// A failed fetch that is neither the sign-in nor the session stays a plain provider error, so
    /// it clears on a later refresh and never asks for a new Session Link.
    func testAServerErrorReportsItsStatus() async throws {
        let (runtime, _) = try kagi { _ in .json(KagiFixtures.starterNorwegianHTML, status: 500) }
        let result = await runtime.refresh()
        XCTAssertEqual(result.failure?.message, ProviderError.requestFailed(500).localizedDescription)
    }

    func testARateLimitedBillingPageSurfacesRetryAfter() async throws {
        let (runtime, _) = try kagi { _ in
            HTTPResponse(statusCode: 429, headers: ["retry-after": "45"], body: Data(KagiFixtures.starterEnglishHTML.utf8))
        }
        let result = await runtime.refresh()
        XCTAssertEqual(result.failure?.kind, .rateLimited(retryAfter: 45))
    }

    func testSignInURLsAreTheRedirectChainAndTheBillingPageIsNot() {
        XCTAssertTrue(KagiSignIn.isSignIn(URL(string: "https://kagi.com/signin")!))
        XCTAssertTrue(KagiSignIn.isSignIn(URL(string: "https://kagi.com/oauth2?service=zitadel")!))
        XCTAssertTrue(KagiSignIn.isSignIn(URL(string: "https://account.kagi.com/login?authRequest=sample")!))
        XCTAssertTrue(KagiSignIn.isSignIn(URL(string: "https://account.kagi.com/loginname?requestId=sample")!))
        XCTAssertFalse(KagiSignIn.isSignIn(URL(string: "https://kagi.com/settings/billing")!))
        XCTAssertFalse(KagiSignIn.isSignIn(URL(string: "https://kagi.com/settings/user_details")!))
    }

    /// The card's meters carry the same rows the mapper produces, and the command line exports
    /// the searches and Assistant keys.
    func testTheDescriptorsMatchTheRowsKagiReports() throws {
        let provider = Account(kind: .kagi, label: "Work")
        let descriptors = AccountProviderRuntime.widgetDescriptors(for: provider)

        XCTAssertEqual(descriptors.map(\.metricLabel), ["Searches", "Assistant", "AI Usage", "Account Balance"])
        XCTAssertEqual(Set(descriptors.flatMap(\.limitResources).map(\.key)),
                       ["searches", "assistant", "aiUsage", "accountBalance"])
    }
}
