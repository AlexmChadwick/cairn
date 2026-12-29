import XCTest
@testable import Cairn

final class LogRedactionTests: XCTestCase {
    func testRedactLogMessageJWTAndBareApiKey() {
        let msg = "token=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U key=sk-1234567890abcdef"
        XCTAssertEqual(LogRedaction.redactLogMessage(msg), "token=[REDACTED] key=[REDACTED]")
    }

    func testRedactLogMessageBearerSchemeToken() {
        let msg = "refresh failed: Authorization: Bearer abc123XYZ456_./-789 rejected"
        XCTAssertEqual(LogRedaction.redactLogMessage(msg), "refresh failed: Authorization: Bearer [REDACTED] rejected")
    }

    func testRedactLogMessageSessionCookieHeader() {
        let msg = "GET kagi.com/billing failed: Cookie: kagi_session=abc123; other=kept"
        XCTAssertEqual(
            LogRedaction.redactLogMessage(msg),
            "GET kagi.com/billing failed: Cookie: [REDACTED]"
        )
    }

    func testRedactLogMessageQueryCredentialAssignments() {
        let msg = "callback https://cli.example/loopback?kagi_session=abc123&token=short"
        XCTAssertEqual(
            LogRedaction.redactLogMessage(msg),
            "callback https://cli.example/loopback?kagi_session=[REDACTED]&token=[REDACTED]"
        )
    }

    func testRedactLogMessageAccountEqAndPaths() {
        let msg = "keychain read: service=Claude Code-credentials, account=rebers path=/opt/homebrew/bin/bunx home=/Users/rebers/.claude"
        XCTAssertEqual(
            LogRedaction.redactLogMessage(msg),
            "keychain read: service=Claude Code-credentials, account=[REDACTED] path=[PATH] home=[PATH]"
        )
    }

    func testRedactLogMessageShortAndLowercaseBearerTokens() {
        XCTAssertEqual(
            LogRedaction.redactLogMessage("sent authorization: bearer fake12 to the host"),
            "sent authorization: Bearer [REDACTED] to the host"
        )
        XCTAssertEqual(LogRedaction.redactLogMessage("Bearer abc"), "Bearer abc", "too short to be a token, left as prose")
    }

    func testRedactLogMessageKagiSessionTokenAndPasswordAssignments() {
        let msg = "kagi_session=fake-kagi-1 token=plainfake password=hunter2 count=3"
        XCTAssertEqual(
            LogRedaction.redactLogMessage(msg),
            "kagi_session=[REDACTED] token=[REDACTED] password=[REDACTED] count=3"
        )
    }

    func testRedactLogMessageCredentialJSONMembers() {
        let msg = #"decode failed near {"access_token": "fake-access", "kagi_session":"fake-kagi", "label":"Work"}"#
        XCTAssertEqual(
            LogRedaction.redactLogMessage(msg),
            #"decode failed near {"access_token":"[REDACTED]", "kagi_session":"[REDACTED]", "label":"Work"}"#
        )
    }

    func testRedactLogMessageSetCookieHeader() {
        XCTAssertEqual(
            LogRedaction.redactLogMessage("response Set-Cookie: kagi_session=fake; Path=/"),
            "response Set-Cookie: [REDACTED]"
        )
    }

    func testRedactLogMessageGitHubTokens() {
        let msg = "copilot failed gho_abcdefghijklmnopqrstuvwxyz0123 and github_pat_11ABCDEFG0abcdefghijkl_mnopqrstuv"
        XCTAssertEqual(LogRedaction.redactLogMessage(msg), "copilot failed [REDACTED] and [REDACTED]")
    }

    func testRedactLogMessageNonBearerAuthorizationAndApiKeyHeader() {
        XCTAssertEqual(
            LogRedaction.redactLogMessage("sent Authorization: Basic dXNlcjpwYXNz to host"),
            "sent Authorization: [REDACTED] to host"
        )
        XCTAssertEqual(
            LogRedaction.redactLogMessage("sent x-api-key: fakekey123 to host"),
            "sent x-api-key: [REDACTED] to host"
        )
    }

    func testPublishableRedactsSecretsAndCapsLength() {
        XCTAssertEqual(
            LogRedaction.publishable("failed: Authorization: Bearer abc123XYZ456 rejected"),
            "failed: Authorization: Bearer [REDACTED] rejected"
        )
        XCTAssertEqual(LogRedaction.publishable("Sign in again."), "Sign in again.")
        let long = String(repeating: "a", count: 500)
        XCTAssertEqual(LogRedaction.publishable(long, limit: 10), String(repeating: "a", count: 10) + "…")
        XCTAssertEqual(LogRedaction.publishable(long).count, 241)
    }

    func testDescribeDecodeFailureNamesPathNotValues() throws {
        struct Entry: Decodable { let id: Int }
        let data = Data(#"{"id":"secret-value-123"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Entry.self, from: data)) { error in
            let text = LogRedaction.describeDecodeFailure(error)
            XCTAssertTrue(text.contains("type mismatch"))
            XCTAssertTrue(text.contains("id"))
            XCTAssertFalse(text.contains("secret-value-123"))
        }
        struct Custom: Error {}
        XCTAssertEqual(LogRedaction.describeDecodeFailure(Custom()), "Custom")
    }

    func testRedactLogMessageOAuthCodeAndVerifierPairs() {
        XCTAssertEqual(
            LogRedaction.redactLogMessage("GET /cb?code=abc123&state=s1&code_verifier=xyz789 status_code=429"),
            "GET /cb?code=[REDACTED]&state=s1&code_verifier=[REDACTED] status_code=429"
        )
    }
}
