import XCTest
@testable import Cairn

final class LogRedactionEdgeTests: XCTestCase {
    private func redact(_ text: String) -> String { LogRedaction.redactLogMessage(text) }

    func testOAuthPairsMatchInAnyCaseButNotInsideLongerNames() {
        XCTAssertEqual(redact("?CODE=abc&Code_Verifier=xyz"), "?CODE=[REDACTED]&Code_Verifier=[REDACTED]")
        XCTAssertEqual(redact("barcode=12345 status_code=500 errorcode=7"), "barcode=12345 status_code=500 errorcode=7")
        XCTAssertEqual(redact("code=abc123"), "code=[REDACTED]")
        XCTAssertEqual(redact("code= next"), "code= next", "nothing to hide after an empty value")
    }

    func testGitHubTokensNeedTheirFullLength() {
        XCTAssertEqual(redact("ghp_abc1234 stays"), "ghp_abc1234 stays")
        XCTAssertEqual(redact("auth ghp_" + String(repeating: "A", count: 36) + " bad"), "auth [REDACTED] bad")
        XCTAssertEqual(redact("gho_" + String(repeating: "b", count: 20)), "[REDACTED]")
        XCTAssertEqual(redact("github_pat_" + String(repeating: "C", count: 22) + "_x9"), "[REDACTED]")
        XCTAssertEqual(redact("github_pat_short"), "github_pat_short")
    }

    func testAuthorizationSchemesAndTheApiKeyHeaderAreHiddenInAnyCase() {
        XCTAssertEqual(redact("Authorization: basic dXNlcjpwYXNz ok"), "Authorization: [REDACTED] ok")
        XCTAssertEqual(redact("AUTHORIZATION: Token abc.def"), "Authorization: [REDACTED]")
        XCTAssertEqual(redact("Authorization: Digest realm=x"), "Authorization: [REDACTED]")
        XCTAssertEqual(redact("X-API-KEY: sk_live_999 done"), "x-api-key: [REDACTED] done")
    }

    func testRedactingTwiceChangesNothingAndPlainTextPassesThrough() {
        let messy = "token=abc code=1 Bearer abcdef123 ghp_" + String(repeating: "z", count: 30) + " /Users/me/x account=me"
        let once = redact(messy)
        XCTAssertEqual(redact(once), once)
        XCTAssertFalse(once.contains("abcdef123"))
        XCTAssertFalse(once.contains("/Users/me"))
        XCTAssertEqual(redact(""), "")
        XCTAssertEqual(redact("Refresh failed (429). Try again later."), "Refresh failed (429). Try again later.")
    }

    func testPublishableCutsOnlyPastTheLimit() {
        let exact = String(repeating: "é", count: 240)
        XCTAssertEqual(LogRedaction.publishable(exact), exact)
        XCTAssertEqual(LogRedaction.publishable(exact + "é"), exact + "…")
        XCTAssertEqual(LogRedaction.publishable("", limit: 5), "")
        XCTAssertEqual(LogRedaction.publishable("abcdef", limit: 0), "…")
    }

    func testPublishableRedactsBeforeItCutsSoNoTokenHalfSurvives() {
        let secret = "token=" + String(repeating: "s", count: 100)
        XCTAssertEqual(LogRedaction.publishable(secret, limit: 8), "token=[R…", "the cut applies to the redacted text")
    }

    func testDecodeFailureDescriptionsNameWhereNotWhat() {
        struct Item: Decodable { let id: Int }
        struct Holder: Decodable { let items: [Item] }
        let decode = { (json: String) -> String in
            do {
                _ = try JSONDecoder().decode(Holder.self, from: Data(json.utf8))
                return "no error"
            } catch {
                return LogRedaction.describeDecodeFailure(error)
            }
        }
        let missing = decode(#"{"items":[{"id":1},{"hunter2":2}]}"#)
        XCTAssertTrue(missing.hasPrefix("DecodingError (key not found) at items"), missing)
        XCTAssertTrue(missing.hasSuffix("items.Index 1"), "the path stops at the object; the missing key is not named: \(missing)")
        XCTAssertFalse(missing.contains("hunter2"))

        let top = decode(#"{"other":"secret"}"#)
        XCTAssertEqual(top, "DecodingError (key not found) at the top level")

        let corrupt = decode("{ not json")
        XCTAssertTrue(corrupt.hasPrefix("DecodingError (data corrupted) at "), corrupt)

        let notObject = decode(#""secret""#)
        XCTAssertEqual(notObject, "DecodingError (type mismatch) at the top level")

        let nulled = decode(#"{"items":null}"#)
        XCTAssertEqual(nulled, "DecodingError (value not found) at items")
    }
}
