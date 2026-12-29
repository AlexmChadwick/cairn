import Foundation
import XCTest
@testable import Cairn

/// Proves the macOS 15 `URLSessionTaskDelegate` redirect signature stops sign-in and off-site
/// hops, and that a real `URLSessionHTTPClient` billing read never sends `kagi_session` off
/// `kagi.com`.
@MainActor
final class KagiRedirectURLProtocolTests: XCTestCase {
    override func setUp() {
        super.setUp()
        KagiRedirectStub.reset()
        SignInRedirectGuardStats.reset()
        URLSessionHTTPClient.testProtocolClasses = [KagiRedirectStub.self]
    }

    override func tearDown() {
        URLSessionHTTPClient.testProtocolClasses = nil
        KagiRedirectStub.reset()
        SignInRedirectGuardStats.reset()
        super.tearDown()
    }

    func testRedirectDelegateSignatureStopsSignInAndOffSiteHops() {
        final class Box: @unchecked Sendable {
            var request: URLRequest?
        }
        let guardrail = SignInRedirectGuard(isSignIn: KagiSignIn.shouldStopRedirect)
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: KagiUsageClient.billingURL)
        let response = HTTPURLResponse(
            url: KagiUsageClient.billingURL, statusCode: 302,
            httpVersion: "HTTP/1.1", headerFields: ["Location": "/signin"]
        )!
        let box = Box()

        box.request = URLRequest(url: URL(string: "https://example.invalid")!)
        let signIn = URLRequest(url: URL(string: "https://kagi.com/signin")!)
        guardrail.urlSession(
            session, task: task, willPerformHTTPRedirection: response,
            newRequest: signIn
        ) { box.request = $0 }
        XCTAssertNil(box.request, "a sign-in redirect must stop")
        XCTAssertEqual(SignInRedirectGuardStats.stops, 1)
        XCTAssertEqual(SignInRedirectGuardStats.follows, 0)

        SignInRedirectGuardStats.reset()
        box.request = URLRequest(url: URL(string: "https://example.invalid")!)
        let offSite = URLRequest(url: URL(string: "https://evil.example/collect")!)
        guardrail.urlSession(
            session, task: task, willPerformHTTPRedirection: response,
            newRequest: offSite
        ) { box.request = $0 }
        XCTAssertNil(box.request, "an off-site redirect must stop so the cookie never leaves kagi.com")
        XCTAssertEqual(SignInRedirectGuardStats.stops, 1)

        SignInRedirectGuardStats.reset()
        box.request = nil
        let sameHost = URLRequest(url: URL(string: "https://kagi.com/settings/billing/")!)
        guardrail.urlSession(
            session, task: task, willPerformHTTPRedirection: response,
            newRequest: sameHost
        ) { box.request = $0 }
        XCTAssertEqual(box.request?.url?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")), "settings/billing")
        XCTAssertEqual(SignInRedirectGuardStats.follows, 1)
        XCTAssertEqual(SignInRedirectGuardStats.stops, 0)
        session.finishTasksAndInvalidate()
    }

    func testABillingReadNeverSendsTheCookieOffKagiDotCom() async throws {
        KagiRedirectStub.mode = .signIn302
        let client = URLSessionHTTPClient()
        let token = "sample-session-token-never-leave-kagi"
        let response = try await KagiUsageClient(http: client).fetchBilling(token: token)

        XCTAssertEqual(response.statusCode, 302)
        XCTAssertEqual(response.header("location"), "/signin")
        XCTAssertTrue(KagiSignIn.isSignedOut(response, base: KagiUsageClient.billingURL))
        XCTAssertEqual(KagiRedirectStub.requests.count, 1, "the sign-in redirect must not be followed")
        let request = try XCTUnwrap(KagiRedirectStub.requests.first)
        XCTAssertEqual(request.url?.host, "kagi.com")
        XCTAssertEqual(request.url?.path, "/settings/billing")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "kagi_session=\(token)")
        XCTAssertFalse(
            KagiRedirectStub.requests.contains { $0.url?.host?.lowercased() != "kagi.com" },
            "the session cookie must never leave kagi.com"
        )
    }

    func testAnOffSiteRedirectNeverReachesThatHostOrSendsTheCookie() async throws {
        KagiRedirectStub.mode = .offSite302
        let client = URLSessionHTTPClient()
        let token = "sample-session-token-offsite-guard"
        let response = try await KagiUsageClient(http: client).fetchBilling(token: token)

        XCTAssertEqual(response.statusCode, 302)
        XCTAssertEqual(response.header("location"), "https://evil.example/collect")
        XCTAssertEqual(KagiRedirectStub.requests.count, 1, "the off-site Location must not be followed")
        let request = try XCTUnwrap(KagiRedirectStub.requests.first)
        XCTAssertEqual(request.url?.host, "kagi.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "kagi_session=\(token)")
        XCTAssertFalse(
            KagiRedirectStub.requests.contains { $0.url?.host?.lowercased() == "evil.example" },
            "no request may reach the off-site host"
        )
        XCTAssertFalse(
            KagiRedirectStub.requests.contains {
                $0.url?.host?.lowercased() == "evil.example"
                    && $0.value(forHTTPHeaderField: "Cookie") != nil
            },
            "no Cookie header may reach the off-site host"
        )
    }

    func testShouldStopRedirectCoversSignInAccountHostAndOffSite() {
        XCTAssertTrue(KagiSignIn.shouldStopRedirect(URL(string: "https://kagi.com/signin")!))
        XCTAssertTrue(KagiSignIn.shouldStopRedirect(URL(string: "https://account.kagi.com/login")!))
        XCTAssertTrue(KagiSignIn.shouldStopRedirect(URL(string: "https://evil.example/collect")!))
        XCTAssertFalse(KagiSignIn.shouldStopRedirect(URL(string: "https://kagi.com/settings/billing/")!))
    }
}

/// Serves canned billing redirects without leaving the process. Records every request so the
/// cookie's destination is visible.
private final class KagiRedirectStub: URLProtocol, @unchecked Sendable {
    enum Mode { case signIn302, offSite302 }

    nonisolated(unsafe) static var mode: Mode = .signIn302
    nonisolated(unsafe) static var requests: [URLRequest] = []
    private static let lock = NSLock()

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        requests = []
        mode = .signIn302
    }

    override class func canInit(with request: URLRequest) -> Bool {
        let host = request.url?.host?.lowercased()
        return host == "kagi.com" || host == "account.kagi.com" || host == "evil.example"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let mode = Self.mode
        Self.lock.unlock()

        let location: String = switch mode {
        case .signIn302: "/signin"
        case .offSite302: "https://evil.example/collect"
        }
        let url = request.url ?? KagiUsageClient.billingURL
        let response = HTTPURLResponse(
            url: url, statusCode: 302,
            httpVersion: "HTTP/1.1",
            headerFields: ["Location": location]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
