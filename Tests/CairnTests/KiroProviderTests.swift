import XCTest
@testable import Cairn

@MainActor
final class KiroProviderTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    nonisolated private static let profileARN = "arn:aws:codewhisperer:us-east-1:000000000000:profile/FIXTURE"
    nonisolated private static let badToken = #"{"__type":"com.amazon.coral.service#AccessDeniedException","message":"The bearer token included in the request is invalid."}"#

    private struct Harness {
        let runtime: AccountProviderRuntime
        let vault: InMemoryCredentialVault
        let http: RoutingHTTPClient
        let account: Account

        var stored: OAuthTokens? {
            guard case .oauth(let tokens)? = try? vault.load(account.id) else { return nil }
            return tokens
        }
    }

    private func harness(
        _ extras: [String: String] = [KiroLogin.identityProviderKey: "Google", KiroLogin.profileARNKey: KiroProviderTests.profileARN],
        handler: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse
    ) throws -> Harness {
        let account = Account(kind: .kiro, label: "kiro@example.com")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(
            accessToken: "old-access", refreshToken: "old-refresh", expiresAt: start.addingTimeInterval(3_600), extras: extras
        )), for: account.id)
        let http = RoutingHTTPClient(handler: handler)
        let now = start
        return Harness(runtime: AccountProviderRuntime(account: account, vault: vault, http: http, now: { now }), vault: vault, http: http, account: account)
    }

    private var profileARN: String { Self.profileARN }

    func testARefreshReadsGetUsageLimitsWithTheAccountsOwnToken() async throws {
        let h = try harness { _ in .json(KiroUsageMapperTests.power) }
        let snapshot = try await h.runtime.refresh().get()

        XCTAssertEqual(snapshot.plan, "Power")
        XCTAssertEqual(snapshot.lines.map(\.label), ["Credits", "Extra Usage"])
        let request = try XCTUnwrap(h.http.requests.first)
        XCTAssertEqual(h.http.requests.count, 1)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.absoluteString, "https://codewhisperer.us-east-1.amazonaws.com/")
        XCTAssertEqual(request.headers["Authorization"], "Bearer old-access")
        XCTAssertEqual(request.headers["X-Amz-Target"], "AmazonCodeWhispererService.GetUsageLimits")
        XCTAssertEqual(request.headers["Content-Type"], "application/x-amz-json-1.0")
        XCTAssertEqual(request.headers["X-Kiro-Idp"], "Google")
        let body = try XCTUnwrap(request.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        XCTAssertEqual(body, ["profileArn": profileARN])
    }

    func testTheUsageReadNeverFollowsARedirectToAnotherHost() async throws {
        let h = try harness { _ in .json(KiroUsageMapperTests.power) }
        _ = try await h.runtime.refresh().get()
        let request = try XCTUnwrap(h.http.requests.first)
        let stops = try XCTUnwrap(request.isSignInRedirect, "the bearer token must not be sent on to another host")
        XCTAssertTrue(stops(URL(string: "https://evil.example/")!))
        XCTAssertTrue(stops(URL(string: "http://codewhisperer.us-east-1.amazonaws.com/")!))
        XCTAssertTrue(stops(URL(string: "https://codewhisperer.us-east-1.amazonaws.com:8443/other")!))
        XCTAssertFalse(stops(URL(string: "https://codewhisperer.us-east-1.amazonaws.com/other")!))
        XCTAssertFalse(stops(URL(string: "https://codewhisperer.us-east-1.amazonaws.com:443/other")!))
        XCTAssertFalse(stops(URL(string: "HTTPS://codewhisperer.us-east-1.amazonaws.com/other")!))
    }

    func testABuilderIDSignInWithoutAProfileSendsAnEmptyBody() async throws {
        let h = try harness([KiroLogin.identityProviderKey: "BuilderId"]) { _ in .json(KiroUsageMapperTests.power) }
        _ = try await h.runtime.refresh().get()
        let body = try XCTUnwrap(h.http.requests.first?.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        XCTAssertEqual(body, [:])
    }

    /// Kiro refuses a stale token with a 403, so that renews the sign-in once, at Kiro's sign-in service.
    func testARefusedTokenIsRenewedOnceAndTheReadRetried() async throws {
        let h = try harness { request in
            if request.url.host == "prod.us-east-1.auth.desktop.kiro.dev" {
                return .json(#"{"accessToken":"new-access","refreshToken":"new-refresh","expiresIn":3600}"#)
            }
            return request.headers["Authorization"] == "Bearer new-access"
                ? .json(KiroUsageMapperTests.power)
                : .json(Self.badToken, status: 403)
        }
        let snapshot = try await h.runtime.refresh().get()

        XCTAssertEqual(snapshot.plan, "Power")
        let renewal = try XCTUnwrap(h.http.requests.first { $0.url.path == "/refreshToken" })
        let renewalBody = try XCTUnwrap(renewal.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        XCTAssertEqual(renewalBody, ["refreshToken": "old-refresh"])
        XCTAssertEqual(h.stored?.accessToken, "new-access")
        XCTAssertEqual(h.stored?.refreshToken, "new-refresh")
        XCTAssertEqual(h.stored?.extras[KiroLogin.profileARNKey], profileARN, "the renewal keeps what the sign-in stored")
    }

    func testABuilderIDRenewalUsesTheClientRegisteredAtSignIn() async throws {
        let extras = [KiroLogin.identityProviderKey: "BuilderId", KiroLogin.clientIDKey: "client-fixture", KiroLogin.clientSecretKey: "secret-fixture"]
        let h = try harness(extras) { request in
            if request.url.host == "oidc.us-east-1.amazonaws.com" {
                return .json(#"{"accessToken":"new-access","expiresIn":3600}"#)
            }
            return request.headers["Authorization"] == "Bearer new-access"
                ? .json(KiroUsageMapperTests.power)
                : .json("{}", status: 401)
        }
        _ = try await h.runtime.refresh().get()

        let renewal = try XCTUnwrap(h.http.requests.first { $0.url.path == "/token" })
        let body = try XCTUnwrap(renewal.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        XCTAssertEqual(body, ["clientId": "client-fixture", "clientSecret": "secret-fixture", "refreshToken": "old-refresh", "grantType": "refresh_token"])
        XCTAssertEqual(h.stored?.refreshToken, "old-refresh", "AWS kept the refresh token, so Cairn keeps it too")
    }

    func testATokenRefusedAfterTheRenewalIsTheExpiredSignIn() async throws {
        let h = try harness { request in
            if request.url.path == "/refreshToken" { return .json(#"{"accessToken":"new-access","expiresIn":3600}"#) }
            return .json(Self.badToken, status: 403)
        }
        guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("a refused token must fail") }
        XCTAssertEqual(failure.kind, .refused)
        XCTAssertEqual(failure.message, ProviderError.signInExpired(.kiro).localizedDescription)
        XCTAssertEqual(h.http.requests.filter { $0.url.path == "/refreshToken" }.count, 1, "one renewal, never a loop")
    }

    func testARefusedRenewalIsTheExpiredSignIn() async throws {
        let h = try harness { request in
            if request.url.path == "/refreshToken" { return .json(#"{"message":"Invalid refresh token"}"#, status: 400) }
            return .json(Self.badToken, status: 403)
        }
        guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("a refused renewal must fail") }
        XCTAssertEqual(failure.message, ProviderError.signInExpired(.kiro).localizedDescription)
    }

    func testAnAccountKiroDoesNotMeterSaysSoWithoutRenewing() async throws {
        let h = try harness { _ in .json(#"{"__type":"AccessDeniedException","reason":"FEATURE_NOT_SUPPORTED"}"#, status: 403) }
        guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("an unmetered account must fail") }
        XCTAssertEqual(failure.message, "Kiro doesn’t share usage for this account.")
        XCTAssertEqual(h.http.requests.count, 1, "a reason about the account is not a stale token")
    }

    func testRateLimitsAndOutagesKeepTheSignIn() async throws {
        for (status, headers, kind) in [
            (429, ["retry-after": "30"], RefreshFailure.Kind.rateLimited(retryAfter: 30)),
            (503, [:] as [String: String], RefreshFailure.Kind.refused)
        ] {
            let h = try harness { _ in HTTPResponse(statusCode: status, headers: headers, body: Data("{}".utf8)) }
            guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("HTTP \(status) must fail") }
            XCTAssertEqual(failure.kind, kind, "HTTP \(status)")
            XCTAssertNotEqual(failure.message, ProviderError.signInExpired(.kiro).localizedDescription, "HTTP \(status)")
            XCTAssertEqual(h.http.requests.count, 1, "HTTP \(status) renews nothing")
        }
    }

    func testANetworkFailureIsUnreachable() async throws {
        let h = try harness { _ in throw URLError(.notConnectedToInternet) }
        guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("no network must fail") }
        XCTAssertEqual(failure.kind, .unreachable)
    }

    func testAnAccountWithNoStoredSignInAsksForANewOne() async throws {
        let account = Account(kind: .kiro, label: "Kiro")
        let http = RoutingHTTPClient { _ in .json("{}") }
        let runtime = AccountProviderRuntime(account: account, vault: InMemoryCredentialVault(), http: http)
        guard case .failure(let failure) = await runtime.refresh() else { return XCTFail("no sign-in must fail") }
        XCTAssertEqual(failure.message, ProviderError.signInExpired(.kiro).localizedDescription)
        XCTAssertTrue(http.requests.isEmpty)
    }

    func testAProfileInAnUnknownRegionSendsTheTokenNowhere() async throws {
        let h = try harness([KiroLogin.profileARNKey: "arn:aws:codewhisperer:ap-south-1:000000000000:profile/FIXTURE"]) { _ in .json("{}") }
        guard case .failure(let failure) = await h.runtime.refresh() else { return XCTFail("an unknown region must fail") }
        XCTAssertEqual(failure.message, "Kiro signed this account in to a region Cairn can’t read usage from yet.")
        XCTAssertTrue(h.http.requests.isEmpty)
    }

    /// The refusal warning carries the Cairn card id and the HTTP status only. A refusal's reason text
    /// comes from the response body, so it must never reach the log line.
    func testTheKiroRefusalLogLineCarriesNeitherTheReasonNorTheBody() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources/Cairn/Providers/Kiro/AccountProviderRuntime+KiroUsage.swift"), encoding: .utf8)
        let logged = source.split(separator: "\n").filter { $0.contains("AppLog.") }
        XCTAssertEqual(logged.count, 1, "the Kiro usage read logs one line; a new one needs its own check")
        // The whole call must match, so an alias for the reason or body can't ride along on this line.
        let line = try XCTUnwrap(logged.first).trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(line, #"AppLog.warn(.http, "\(account.cardID) Kiro refused the usage read (HTTP \(response.statusCode))")"#)
    }
}
