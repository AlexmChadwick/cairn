import XCTest
@testable import CairnCLI

final class CLIArgumentsTests: XCTestCase {
    func testParsesNoProviderWhenNoneIsGiven() throws {
        XCTAssertNil(try CLIArguments.parse([]).providerID)
    }

    func testParsesHelpAndVersionFlags() throws {
        XCTAssertTrue(try CLIArguments.parse(["-h"]).showHelp)
        XCTAssertTrue(try CLIArguments.parse(["--help"]).showHelp)
        XCTAssertTrue(try CLIArguments.parse(["-v"]).showVersion)
        XCTAssertTrue(try CLIArguments.parse(["--version"]).showVersion)
    }

    func testAcceptsZeroSevensForceFlag() throws {
        XCTAssertEqual(try CLIArguments.parse(["--force", "Codex"]), CLIArguments(providerID: "codex", force: true))
    }

    func testRejectsUnknownOptionsAndMultipleProviders() {
        XCTAssertThrowsError(try CLIArguments.parse(["--json"]))
        XCTAssertThrowsError(try CLIArguments.parse(["claude", "codex"]))
    }

    func testRejectsABlankProviderInsteadOfReportingAnUnknownOne() {
        XCTAssertThrowsError(try CLIArguments.parse([""])) { XCTAssertEqual($0 as? CLIError, .usage("The provider cannot be empty.")) }
        XCTAssertThrowsError(try CLIArguments.parse(["  "]))
    }

    func testTrimsSurroundingWhitespaceFromTheProvider() throws {
        XCTAssertEqual(try CLIArguments.parse([" Claude\n"]).providerID, "claude")
    }

    func testABareDashIsAnUnknownOptionNotAProvider() {
        XCTAssertThrowsError(try CLIArguments.parse(["-"]))
    }
}
