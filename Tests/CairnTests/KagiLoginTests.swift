import XCTest
@testable import Cairn

/// The Session Link parser: a full link (with or without the `q=%s` some share buttons add) and a
/// bare token all yield the token alone, and a link without a token is refused. The samples are
/// stand-ins, not real tokens, and no assertion prints one.
final class KagiSessionTokenTests: XCTestCase {
    func testALinkOrABareTokenParsesToTheTokenOnly() throws {
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=first-sample-token"), "first-sample-token")
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=second-sample-token&q=%s"), "second-sample-token")
        XCTAssertEqual(KagiSessionToken.parse("  third-sample-token  "), "third-sample-token")
        XCTAssertNil(KagiSessionToken.parse("token=fourth-sample-token"))
        XCTAssertNil(KagiSessionToken.parse("token="))
        XCTAssertNil(KagiSessionToken.parse("https://kagi.com/search"))
        XCTAssertNil(KagiSessionToken.parse("   "))
    }

    func testAPercentEncodedTokenIsDecoded() throws {
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=fifth%2Dsample%2Dtoken"), "fifth-sample-token")
    }

    func testOnlyHttpsKagiDotComLinksAndBareTokensAreAccepted() {
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=host-ok-token"), "host-ok-token")
        XCTAssertNil(KagiSessionToken.parse("http://kagi.com/search?token=http-token"))
        XCTAssertNil(KagiSessionToken.parse("https://evilkagi.com/search?token=evil-token"))
        XCTAssertNil(KagiSessionToken.parse("https://kagi.com.evil/search?token=suffix-token"))
        XCTAssertNil(KagiSessionToken.parse("token="))
        XCTAssertNil(KagiSessionToken.parse("token=not-a-bare-token"))
        XCTAssertEqual(KagiSessionToken.parse("bare-sample-token"), "bare-sample-token")
    }

    /// Every shape a Session Link paste takes: extra parameters in either order, a fragment, a
    /// percent-encoded `+` (which stays `+`), a raw `+`, the whole link encoded once, and quotes
    /// or brackets wrapped around it. A password sentence and a URL with no token send nothing.
    func testEverySessionLinkShapeResolvesToTheToken() {
        XCTAssertEqual(
            KagiSessionToken.parse("https://kagi.com/search?q=%s&token=sixth-sample-token&lang=en#results"),
            "sixth-sample-token"
        )
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/settings/billing?token=seventh-sample-token"), "seventh-sample-token")
        XCTAssertNil(KagiSessionToken.parse("Token=eighth-sample-token"))
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=ab%2Bcd%3D%3D"), "ab+cd==")
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=ab+cd"), "ab+cd")
        XCTAssertEqual(KagiSessionToken.parse("ab%2Bcd"), "ab+cd")
        XCTAssertEqual(
            KagiSessionToken.parse("https%3A%2F%2Fkagi.com%2Fsearch%3Ftoken%3Dninth-sample-token%26q%3D%25s"),
            "ninth-sample-token"
        )
        XCTAssertEqual(KagiSessionToken.parse("\"https://kagi.com/search?token=tenth-sample-token&q=%s\""), "tenth-sample-token")
        XCTAssertEqual(KagiSessionToken.parse("<https://kagi.com/search?token=eleventh-sample-token>"), "eleventh-sample-token")
        XCTAssertEqual(KagiSessionToken.parse("https://kagi.com/search?token=twelfth-sample-token;evil=1"), "twelfth-sample-token")
        XCTAssertNil(KagiSessionToken.parse("https://kagi.com/search?sessiontoken=not-the-query"))
        XCTAssertNil(KagiSessionToken.parse("https://kagi.com/search?token="))
        XCTAssertNil(KagiSessionToken.parse("https://kagi.com/search?token=%20"))
        XCTAssertNil(KagiSessionToken.parse("not a session link"))
    }
}

@MainActor
final class KagiLoginTests: XCTestCase {
    func testALoginStoresOnlyTheTokenFromThePastedLinkAndReadsBillingOnce() async throws {
        let http = RoutingHTTPClient { _ in .json(KagiFixtures.starterNorwegianHTML) }
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        continuation.yield("https://kagi.com/search?token=sample-session-token&q=%s")
        continuation.finish()

        let result = try await KagiLogin(http: http).login(prompt: { _ in }, pastedCode: stream)

        XCTAssertEqual(result.label, "Kagi")
        guard case .apiKey(let stored) = result.credential else {
            return XCTFail("the login must store an API-key credential")
        }
        XCTAssertEqual(stored, "sample-session-token", "only the token is stored, never the link")
        XCTAssertNotEqual(stored, "https://kagi.com/search?token=sample-session-token&q=%s")

        XCTAssertEqual(http.requests.count, 1)
        XCTAssertEqual(http.requests[0].method, "GET")
        XCTAssertEqual(http.requests[0].url.path, "/settings/billing")
        XCTAssertEqual(http.requests[0].headers["Cookie"], "kagi_session=sample-session-token")
        let decides = try XCTUnwrap(http.requests[0].isSignInRedirect)
        XCTAssertTrue(decides(URL(string: "https://kagi.com/signin")!))
        XCTAssertTrue(decides(URL(string: "https://account.kagi.com/login")!))
        XCTAssertTrue(decides(URL(string: "https://evil.example/collect")!))
        XCTAssertFalse(decides(URL(string: "https://kagi.com/settings/billing")!))
    }

    func testALinkKagiRejectsIsRefusedWithTheSessionLinkAdvice() async throws {
        let http = RoutingHTTPClient { _ in .json("", status: 401) }
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        continuation.yield("https://kagi.com/search?token=sample-session-token")
        continuation.finish()

        do {
            _ = try await KagiLogin(http: http).login(prompt: { _ in }, pastedCode: stream)
            XCTFail("a rejected session link signed in")
        } catch {
            XCTAssertEqual(
                error.localizedDescription,
                "\(KagiUsageMapper.signedOutMessage) Copy a fresh Session Link from Kagi Settings, Account."
            )
        }
    }

    func testAPasteWithNoTokenSendsNothingAndExplainsThePaste() async throws {
        let http = RoutingHTTPClient { _ in .json(KagiFixtures.starterNorwegianHTML) }
        let (stream, continuation) = AsyncStream.makeStream(of: String.self)
        continuation.yield("https://kagi.com/search")
        continuation.finish()

        do {
            _ = try await KagiLogin(http: http).login(prompt: { _ in }, pastedCode: stream)
            XCTFail("a paste with no token signed in")
        } catch {
            XCTAssertEqual(
                error.localizedDescription,
                "Paste the Session Link from Kagi Settings, Account. The link looks like a kagi.com address with a token, or paste the token itself."
            )
        }
        XCTAssertTrue(http.requests.isEmpty, "a paste without a token must make no request")
    }
}
