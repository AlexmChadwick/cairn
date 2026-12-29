import XCTest
import os
@testable import Cairn

/// Kiro's device sign-ins against recorded answer shapes. Every token here is made up.
final class KiroLoginTests: XCTestCase {
    private func emptyInput() -> AsyncStream<String> {
        AsyncStream { $0.finish() }
    }

    private static func jsonBody(_ request: HTTPRequest) -> [String: Any]? {
        guard let body = request.body else { return nil }
        return try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    }

    func testGoogleSignInUsesKirosDeviceFlowAndNamesTheAccountByEmail() async throws {
        let http = RoutingHTTPClient { request in
            switch (request.url.host ?? "", request.url.path) {
            case ("prod.us-east-1.auth.desktop.kiro.dev", "/oauth/device/authorization"):
                .json(#"{"deviceCode":"device","userCode":"KIRO-CODE","verificationUri":"https://app.kiro.dev/device","verificationUriComplete":"https://app.kiro.dev/device?code=KIRO-CODE","expiresInMilliseconds":600000,"intervalInMilliseconds":1000}"#)
            case ("prod.us-east-1.auth.desktop.kiro.dev", "/oauth/device/poll"):
                .json(#"{"status":"authorized","accessToken":"kiro-access","refreshToken":"kiro-refresh","profileArn":"arn:aws:codewhisperer:us-east-1:000000000000:profile/FIXTURE","expiresIn":3600}"#)
            case ("codewhisperer.us-east-1.amazonaws.com", "/"):
                .json(KiroUsageMapperTests.power)
            default:
                .json("{}", status: 404)
            }
        }
        let prompt = OSAllocatedUnfairLock<LoginPrompt?>(initialState: nil)

        let result = try await KiroLogin(signIn: .google, http: http).login(
            prompt: { value in prompt.withLock { $0 = value } },
            pastedCode: emptyInput()
        )

        XCTAssertEqual(result.label, "kiro@example.com")
        guard case .oauth(let tokens) = result.credential else { return XCTFail("a Kiro sign-in is OAuth") }
        XCTAssertEqual(tokens.accessToken, "kiro-access")
        XCTAssertEqual(tokens.refreshToken, "kiro-refresh")
        XCTAssertNotNil(tokens.expiresAt)
        XCTAssertEqual(tokens.extras[KiroLogin.identityProviderKey], "Google")
        XCTAssertEqual(tokens.extras[KiroLogin.profileARNKey], "arn:aws:codewhisperer:us-east-1:000000000000:profile/FIXTURE")
        XCTAssertEqual(tokens.extras[OAuthTokens.identityKey], "kiro:user-fixture-1")
        guard case .deviceCode(let userCode, let url)? = prompt.withLock({ $0 }) else { return XCTFail("a device code is shown") }
        XCTAssertEqual(userCode, "KIRO-CODE")
        XCTAssertEqual(url, URL(string: "https://app.kiro.dev/device?code=KIRO-CODE"), "the page opens with the code filled in")
        let start = try XCTUnwrap(http.requests.first { $0.url.path == "/oauth/device/authorization" })
        XCTAssertEqual(Self.jsonBody(start) as? [String: String], ["clientId": "Kiro-CLI", "loginProvider": "Google"])
    }

    func testGitHubSignInAsksKiroForGitHub() async throws {
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case "/oauth/device/authorization":
                .json(#"{"deviceCode":"device","userCode":"CODE","verificationUriComplete":"https://app.kiro.dev/device?code=CODE"}"#)
            case "/oauth/device/poll":
                .json(#"{"status":"authorized","accessToken":"kiro-access","refreshToken":"kiro-refresh","profileArn":"arn:aws:codewhisperer:us-east-1:000000000000:profile/FIXTURE"}"#)
            default:
                .json("{}", status: 500)
            }
        }
        let result = try await KiroLogin(signIn: .github, http: http).login(prompt: { _ in }, pastedCode: emptyInput())

        XCTAssertEqual(result.label, "Kiro Account", "a failed usage read keeps the default name")
        let start = try XCTUnwrap(http.requests.first { $0.url.path == "/oauth/device/authorization" })
        XCTAssertEqual(Self.jsonBody(start)?["loginProvider"] as? String, "Github")
    }

    func testAnExpiredDeviceCodeFailsTheSignIn() async throws {
        let http = RoutingHTTPClient { request in
            request.url.path == "/oauth/device/authorization"
                ? .json(#"{"deviceCode":"device","userCode":"CODE","verificationUri":"https://app.kiro.dev/device"}"#)
                : .json(#"{"status":"expired_token"}"#)
        }
        do {
            _ = try await KiroLogin(signIn: .google, http: http).login(prompt: { _ in }, pastedCode: emptyInput())
            XCTFail("an expired code must fail")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The Kiro sign-in code expired. Try signing in again.")
        }
    }

    func testBuilderIDSignInRegistersAClientAndKeepsItForRenewal() async throws {
        let http = RoutingHTTPClient { request in
            switch (request.url.host ?? "", request.url.path) {
            case ("oidc.us-east-1.amazonaws.com", "/client/register"):
                .json(#"{"clientId":"client-fixture","clientSecret":"secret-fixture","clientSecretExpiresAt":1900000000}"#)
            case ("oidc.us-east-1.amazonaws.com", "/device_authorization"):
                .json(#"{"deviceCode":"device","userCode":"AWS-CODE","verificationUri":"https://view.awsapps.com/start/#/device","verificationUriComplete":"https://view.awsapps.com/start/#/device?user_code=AWS-CODE","expiresIn":600,"interval":1}"#)
            case ("oidc.us-east-1.amazonaws.com", "/token"):
                .json(#"{"accessToken":"aws-access","refreshToken":"aws-refresh","expiresIn":3600,"tokenType":"Bearer"}"#)
            case ("codewhisperer.us-east-1.amazonaws.com", "/"):
                .json(KiroUsageMapperTests.power)
            default:
                .json("{}", status: 404)
            }
        }
        let result = try await KiroLogin(signIn: .builderID, http: http).login(prompt: { _ in }, pastedCode: emptyInput())

        guard case .oauth(let tokens) = result.credential else { return XCTFail("a Kiro sign-in is OAuth") }
        XCTAssertEqual(tokens.accessToken, "aws-access")
        XCTAssertEqual(tokens.extras[KiroLogin.identityProviderKey], "BuilderId")
        XCTAssertEqual(tokens.extras[KiroLogin.clientIDKey], "client-fixture")
        XCTAssertEqual(tokens.extras[KiroLogin.clientSecretKey], "secret-fixture")
        XCTAssertNil(tokens.extras[KiroLogin.profileARNKey])
        let register = try XCTUnwrap(http.requests.first { $0.url.path == "/client/register" })
        XCTAssertEqual(Self.jsonBody(register)?["clientType"] as? String, "public")
        XCTAssertEqual(Self.jsonBody(register)?["scopes"] as? [String], KiroLogin.scopes)
        let device = try XCTUnwrap(http.requests.first { $0.url.path == "/device_authorization" })
        XCTAssertEqual(Self.jsonBody(device)?["startUrl"] as? String, "https://view.awsapps.com/start")
        let token = try XCTUnwrap(http.requests.first { $0.url.path == "/token" })
        XCTAssertEqual(Self.jsonBody(token)?["grantType"] as? String, "urn:ietf:params:oauth:grant-type:device_code")
        XCTAssertEqual(Self.jsonBody(token)?["deviceCode"] as? String, "device")
    }

    func testOnlyKiroAndAWSSignInPagesAreOpened() throws {
        for good in [
            "https://app.kiro.dev/device?code=ABCD", "https://kiro.dev/device", "https://view.awsapps.com/start/#/device",
            "https://d-1234567890.awsapps.com/start", "https://device.sso.us-east-1.amazonaws.com/", "https://device.sso.eu-central-1.amazonaws.com/?user_code=ABCD"
        ] {
            XCTAssertEqual(try KiroLogin.verificationURL(good), URL(string: good), good)
        }
        for bad in [
            "http://app.kiro.dev/device", "https://evil.example/device", "https://kiro.dev.evil.example/device",
            "https://notkiro.dev/device", "https://evilawsapps.com/", "https://sso.us-east-1.amazonaws.com/",
            "https://device.sso.us-east-1.amazonaws.com.evil.example/", "https://user@app.kiro.dev/device",
            "https://app.kiro.dev:8443/device", "https://amazonaws.com/"
        ] {
            XCTAssertThrowsError(try KiroLogin.verificationURL(bad), bad) { error in
                XCTAssertNotNil((error as? LoginError)?.errorDescription, bad)
            }
        }
        XCTAssertThrowsError(try KiroLogin.verificationURL(nil, "not a url")) { error in
            guard case LoginError.invalidResponse = error else { return XCTFail("no usable page is an invalid response") }
        }
    }

    func testASignInThatPointsAtAnotherHostIsRefusedBeforeAnyPrompt() async {
        let http = RoutingHTTPClient { request in
            request.url.path == "/oauth/device/authorization"
                ? .json(#"{"deviceCode":"device","userCode":"CODE","verificationUri":"https://evil.example/device","expiresInMilliseconds":600000}"#)
                : .json("{}", status: 404)
        }
        let prompt = OSAllocatedUnfairLock<LoginPrompt?>(initialState: nil)
        do {
            _ = try await KiroLogin(signIn: .github, http: http).login(
                prompt: { value in prompt.withLock { $0 = value } }, pastedCode: emptyInput()
            )
            XCTFail("an unknown sign-in page signed in")
        } catch {
            XCTAssertNotNil((error as? LoginError)?.errorDescription)
        }
        XCTAssertNil(prompt.withLock { $0 })
    }

    func testKiroSignInRequestsNeverFollowARedirectToAnotherHost() async throws {
        let http = RoutingHTTPClient { _ in .json("{}", status: 404) }
        _ = try await KiroLogin.postJSON(KiroLogin.authServiceURL.appending(path: "refreshToken"), fields: ["refreshToken": "r"], using: http)
        _ = try await KiroLogin.postAWSJSON(KiroLogin.oidcURL.appending(path: "token"), ["grantType": "refresh_token"], http: http)
        XCTAssertEqual(http.requests.count, 2)
        for request in http.requests {
            let stops = try XCTUnwrap(request.isSignInRedirect, "\(request.url) must not follow redirects freely")
            XCTAssertTrue(stops(URL(string: "https://evil.example/collect")!))
            XCTAssertTrue(stops(URL(string: "http://\(request.url.host!)/downgrade")!), "no downgrade to http")
            XCTAssertTrue(stops(URL(string: "https://\(request.url.host!).evil.example/")!))
            XCTAssertTrue(stops(URL(string: "https://\(request.url.host!):8443/other-port")!), "another port stops")
            XCTAssertFalse(stops(URL(string: "https://\(request.url.host!)/elsewhere")!), "the same host is allowed")
            XCTAssertFalse(stops(URL(string: "https://\(request.url.host!):443/elsewhere")!), "an explicit 443 is the same port")
            XCTAssertFalse(stops(URL(string: "HTTPS://\(request.url.host!)/elsewhere")!), "the scheme is case-insensitive")
        }
    }

    func testOIDCErrorsReadFromTheBodyOrTheExceptionType() {
        XCTAssertEqual(KiroLogin.oidcError(.json(#"{"error":"authorization_pending"}"#, status: 400)), "authorization_pending")
        XCTAssertEqual(KiroLogin.oidcError(.json(#"{"__type":"com.amazonaws.ssooidc#SlowDownException"}"#, status: 400)), "slow_down")
        XCTAssertEqual(KiroLogin.oidcError(HTTPResponse(
            statusCode: 400, headers: ["x-amzn-errortype": "ExpiredTokenException:http://internal.amazon.com/coral/"], body: Data()
        )), "expired_token")
        XCTAssertNil(KiroLogin.oidcError(.json("{}", status: 500)))
    }
}
