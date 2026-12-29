import XCTest
@testable import Cairn

final class KiroScopeSafetyTests: XCTestCase {
    func testKiroLoginScopesAreReducedToLeastPrivilege() {
        XCTAssertEqual(KiroLogin.scopes, ["codewhisperer:analysis"], "Must request only the analysis scope for reading usage")
    }
}
