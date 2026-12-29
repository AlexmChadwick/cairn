import AppKit
import SwiftUI
import XCTest
@testable import Cairn

@MainActor
final class CompactLayoutViewTests: XCTestCase {
    private func family(rows: Int, accounts: Int = 1) -> DashboardFamily {
        let lines = (0..<rows).map { index in
            let provider = Provider(id: "cursor", kind: .cursor)
            let data = WidgetData(title: "Limit \(index)", kind: .percent, used: 25, limit: 100)
            return DashboardLine(
                descriptor: WidgetDescriptor(provider: provider, key: "limit\(index)", metricLabel: data.title, sample: data),
                data: data
            )
        }
        let members = (0..<accounts).map { index in
            var provider = Provider(id: "cursor-\(index)", kind: .cursor)
            provider.accountLabel = "alex\(index)@example.com"
            return DashboardAccount(provider: provider, lines: lines)
        }
        return DashboardFamily(id: "cursor", provider: members[0].provider, accounts: members)
    }

    private func height(_ family: DashboardFamily, _ density: DashboardDensity) -> CGFloat {
        let soleAccount: DashboardAccount? = family.accounts.count == 1 ? family.accounts[0] : nil
        let caption: AnyView? = soleAccount.map { account in
            AnyView(DashboardAccountCaption(account: account, plan: "Ultra", isInHeader: true))
        }
        let hasSiblings = family.accounts.count > 1
        let section = DashboardProviderSection(family: family) { _ in
            DashboardProviderHeader(family: family, caption: caption)
        } account: { account in
            DashboardAccountRows(account: account, plan: "Ultra", hasSiblingAccounts: hasSiblings)
        }
        let width: CGFloat = PanelMetrics.width - 2 * PanelMetrics.margin
        let framed = section.frame(width: width).environment(\.dashboardDensity, density)
        let host = NSHostingView(rootView: framed)
        let fitting: CGSize = host.fittingSize
        return fitting.height
    }

    func testRegularSectionKeepsItsHeight() {
        let captionHeight: CGFloat = DashboardGrid.captionHeight
        let measured: CGFloat = height(family(rows: 1), .regular)
        let top = CGFloat(24) + CGFloat(4) + CGFloat(8)
        let bottom = CGFloat(4) + CGFloat(22) + CGFloat(10)
        let expected: CGFloat = top + captionHeight + bottom
        XCTAssertEqual(measured, expected, accuracy: 0.5)
    }

    func testCompactMovesASoleAccountsCaptionOntoTheProvidersLine() {
        let oneRowMeasured: CGFloat = height(family(rows: 1), .compact)
        let oneRowExpected = CGFloat(20 + 4 + 6) + CGFloat(18) + CGFloat(6)
        XCTAssertEqual(oneRowMeasured, oneRowExpected, accuracy: 0.5)

        let threeRowMeasured: CGFloat = height(family(rows: 3), .compact)
        let threeRowExpected = CGFloat(20 + 4 + 6) + CGFloat(3) * CGFloat(18) + CGFloat(6)
        XCTAssertEqual(threeRowMeasured, threeRowExpected, accuracy: 0.5)
    }

    func testCompactKeepsEachSiblingsCaptionInTheCard() {
        let captionHeight: CGFloat = DashboardGrid.captionHeight
        let measured: CGFloat = height(family(rows: 1, accounts: 2), .compact)
        let perAccount: CGFloat = captionHeight + CGFloat(4) + CGFloat(18)
        let expected: CGFloat = CGFloat(20 + 4 + 6) + CGFloat(2) * perAccount + CGFloat(4) + CGFloat(6)
        XCTAssertEqual(measured, expected, accuracy: 0.5)
    }

    func testCompactKeepsTheCaptionOfAnAccountWithNoRows() {
        let captionHeight: CGFloat = DashboardGrid.captionHeight
        let measured: CGFloat = height(family(rows: 0), .compact)
        let expected: CGFloat = CGFloat(20 + 4 + 6) + captionHeight + CGFloat(6)
        XCTAssertEqual(measured, expected, accuracy: 0.5)
    }
}
