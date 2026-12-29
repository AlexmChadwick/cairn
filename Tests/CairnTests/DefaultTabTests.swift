import XCTest
@testable import Cairn

@MainActor
final class DefaultTabTests: XCTestCase {
    func testColdLaunchAndReopenUseTheDefaultEvenAfterAnotherTabWasSelected() {
        let defaults = isolatedDefaults()
        let popover = PopoverState()

        popover.show(dashboardTab: .allUsage)
        popover.show(dashboardTab: .preferred(in: defaults))
        XCTAssertEqual(popover.dashboardTab, .priority)

        defaults.set(DashboardTab.allUsage.rawValue, forKey: DashboardTab.defaultKey)
        popover.dashboardTab = .priority
        popover.show(dashboardTab: .preferred(in: defaults))
        XCTAssertEqual(popover.dashboardTab, .allUsage)
    }

    func testClosingThePanelReturnsSettingsToItsFirstTab() {
        let popover = PopoverState()
        popover.settingsTab = .alerts
        popover.reset()
        XCTAssertEqual(popover.settingsTab, .general)
    }

    func testSettingsTabArrowsMoveWithoutWrapping() {
        XCTAssertEqual(SettingsTab.general.neighbor(by: -1), nil)
        XCTAssertEqual(SettingsTab.general.neighbor(by: 1), .display)
        XCTAssertEqual(SettingsTab.display.neighbor(by: 1), .alerts)
        XCTAssertEqual(SettingsTab.alerts.neighbor(by: 1), .advanced)
        XCTAssertEqual(SettingsTab.advanced.neighbor(by: 1), nil)
        XCTAssertEqual(SettingsTab.advanced.neighbor(by: -1), .alerts)
    }

    func testReturnReachesAFocusedTextFieldOnly() {
        XCTAssertTrue(FocusedReturn.shouldDeliver(isTextField: true, isEnabled: true))
        XCTAssertFalse(FocusedReturn.shouldDeliver(isTextField: true, isEnabled: false))
        XCTAssertFalse(FocusedReturn.shouldDeliver(isTextField: false, isEnabled: true))
    }
}
