#if DEBUG || CAIRN_DEVELOPMENT
import XCTest
@testable import Cairn

/// The development-only fixture hook for Import from OpenUsage. Every test passes the bundle id,
/// environment, and arguments itself, so none depends on how the test process was launched.
@MainActor
final class OpenUsageImportFixtureTests: XCTestCase {
    private static let devID = APIKeyV1Files.developmentBundleIdentifier

    /// The fixture checked in under `script/fixtures/openusage-import`.
    private static let shippedFixture = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "script/fixtures/openusage-import", directoryHint: .isDirectory)

    func testOnlyTheDevelopmentBundleHonorsAFixture() throws {
        let folder = try makeFixtureHome()
        let environment = [OpenUsageImportFixture.environmentKey: folder.path()]
        XCTAssertNil(OpenUsageImportFixture.current(bundleIdentifier: "com.alexmchadwick.cairn", environment: environment, arguments: []))
        XCTAssertNil(OpenUsageImportFixture.current(bundleIdentifier: nil, environment: environment, arguments: []))
        XCTAssertNotNil(OpenUsageImportFixture.current(bundleIdentifier: Self.devID, environment: environment, arguments: []))
    }

    func testTheLaunchArgumentWinsOverTheEnvironment() throws {
        let fromArgument = try makeFixtureHome()
        let fixture = OpenUsageImportFixture.current(
            bundleIdentifier: Self.devID,
            environment: [OpenUsageImportFixture.environmentKey: try makeFixtureHome().path()],
            arguments: ["Cairn", OpenUsageImportFixture.argument, fromArgument.path()]
        )
        XCTAssertEqual(fixture?.folder.lastPathComponent, fromArgument.lastPathComponent)
    }

    func testAMissingFolderOrAMissingValueLeavesTheImportOff() {
        XCTAssertNil(OpenUsageImportFixture.current(
            bundleIdentifier: Self.devID,
            environment: [OpenUsageImportFixture.environmentKey: "/nonexistent/openusage-fixture-\(UUID().uuidString)"],
            arguments: []
        ))
        XCTAssertNil(OpenUsageImportFixture.current(bundleIdentifier: Self.devID, environment: [:], arguments: ["Cairn", OpenUsageImportFixture.argument]))
    }

    func testTheShippedFixtureImportsWithoutTouchingTheRealHome() async throws {
        let fixture = OpenUsageImportFixture(folder: Self.shippedFixture)
        let source = fixture.source()
        XCTAssertTrue(OpenUsageImport.isPresent(in: source))
        XCTAssertEqual(source.home, fixture.home)

        let cairnHome = try makeFixtureHome()
        let (store, _, cairn) = makeCairnStore()
        let flow = OpenUsageImportFlow(store: store, source: source, cairnDefaults: cairn, cairnHome: cairnHome)
        XCTAssertEqual(flow.preview.accounts.map(\.label), ["Fixture OpenRouter", "Fixture Kagi", "Fixture Without a Sign-In", "Z.ai Account"])

        await flow.importNow()

        guard case .result(let result) = flow.phase else { return XCTFail("the import ends on its result") }
        XCTAssertEqual(result.importedAccounts.map(\.title), ["Fixture OpenRouter", "Fixture Kagi", "Z.ai Account"])
        XCTAssertTrue(result.notImported.contains { $0.title == "Fixture Without a Sign-In (Mistral)" })
        XCTAssertTrue(result.notImported.contains { $0.title == "Fixture From a Newer OpenUsage" })
        XCTAssertEqual(cairn.string(forKey: "timeFormat"), "24h")
        XCTAssertTrue(result.failed.isEmpty, "\(result.failed)")
    }
}
#endif
