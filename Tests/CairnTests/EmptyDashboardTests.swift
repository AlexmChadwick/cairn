import XCTest
@testable import Cairn

@MainActor
final class EmptyDashboardTests: XCTestCase {
    func testOnlyAnInstallThat07RanOnSaysWhyItsAccountsAreGone() {
        let upgraded = isolatedDefaults()
        upgraded.set(1, forKey: "cairn.settings.schemaVersion")

        let fresh = EmptyDashboardView(defaults: isolatedDefaults()) {}.copy
        XCTAssertEqual(fresh.title, "Add an Account")
        XCTAssertEqual(
            fresh.message,
            "Cairn tracks as many accounts as you add, including more than one for the same provider. Add an account to see its usage here."
        )

        let welcome = EmptyDashboardView(defaults: upgraded) {}.copy
        XCTAssertEqual(welcome.title, "Welcome Back")
        XCTAssertEqual(
            welcome.message,
            "Cairn no longer reads your local accounts automatically. Add back any accounts you’d like it to track, including more than one for the same provider."
        )
    }
}
