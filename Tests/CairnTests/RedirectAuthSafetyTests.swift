import Foundation
import XCTest
@testable import Cairn

final class RedirectAuthSafetyTests: XCTestCase {
    func testCarriesSensitiveAuthDetectsAuthorizationAndCookieHeadersCaseInsensitively() {
        let authLower = HTTPRequest(method: "GET", url: URL(string: "https://example.com")!, headers: ["authorization": "Bearer token"], body: nil, timeout: 15)
        XCTAssertTrue(authLower.carriesSensitiveAuth)

        let authUpper = HTTPRequest(method: "GET", url: URL(string: "https://example.com")!, headers: ["AUTHORIZATION": "Bearer token"], body: nil, timeout: 15)
        XCTAssertTrue(authUpper.carriesSensitiveAuth)

        let cookieMixed = HTTPRequest(method: "GET", url: URL(string: "https://example.com")!, headers: ["Cookie": "session=123"], body: nil, timeout: 15)
        XCTAssertTrue(cookieMixed.carriesSensitiveAuth)

        let noAuth = HTTPRequest(method: "GET", url: URL(string: "https://example.com")!, headers: ["Accept": "application/json"], body: nil, timeout: 15)
        XCTAssertFalse(noAuth.carriesSensitiveAuth)
    }

    func testSameHostRedirectAllowsSameOriginAndBlocksOthers() {
        let origin = URL(string: "https://api.example.com/v1/usage")!
        let policy = URLSessionHTTPClient.sameHostRedirect(from: origin)

        // Same host, scheme, default port: allow (returns false)
        XCTAssertFalse(policy(URL(string: "https://api.example.com/v1/usage/next")!))
        XCTAssertFalse(policy(URL(string: "https://api.example.com:443/v1/usage/next")!))

        // Different host: block (returns true)
        XCTAssertTrue(policy(URL(string: "https://evil.example.com/collect")!))
        XCTAssertTrue(policy(URL(string: "https://example.com/collect")!))

        // Different scheme: block (returns true)
        XCTAssertTrue(policy(URL(string: "http://api.example.com/v1/usage")!))

        // Different port: block (returns true)
        XCTAssertTrue(policy(URL(string: "https://api.example.com:8443/v1/usage")!))
    }

    func testSignInRedirectGuardStopsCrossHostRedirectForSensitiveAuth() {
        final class Box: @unchecked Sendable {
            var request: URLRequest?
        }
        let origin = URL(string: "https://api.provider.com/usage")!
        let guardrail = SignInRedirectGuard(isSignIn: URLSessionHTTPClient.sameHostRedirect(from: origin))
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: origin)
        let response = HTTPURLResponse(
            url: origin, statusCode: 302,
            httpVersion: "HTTP/1.1", headerFields: ["Location": "https://attacker.com/steal"]
        )!
        let box = Box()

        box.request = URLRequest(url: URL(string: "https://initial.invalid")!)
        let offSite = URLRequest(url: URL(string: "https://attacker.com/steal")!)
        guardrail.urlSession(
            session, task: task, willPerformHTTPRedirection: response,
            newRequest: offSite
        ) { box.request = $0 }

        XCTAssertNil(box.request, "Cross-host redirect must be stopped to protect credentials")
    }
}
