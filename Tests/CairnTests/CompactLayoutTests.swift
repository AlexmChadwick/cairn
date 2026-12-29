import XCTest
@testable import Cairn

final class CompactLayoutTests: XCTestCase {
    /// `Theme.Spacing`, xs through xxl.
    private static let spacingScale: Set<CGFloat> = [4, 6, 8, 10, 12, 14]

    func testCompactLayoutIsOffByDefaultAndReadsWhatSettingsSaved() {
        let defaults = isolatedDefaults()
        XCTAssertFalse(CompactLayoutSetting.isEnabled(in: defaults), "off until the user turns it on")
        defaults.set(true, forKey: CompactLayoutSetting.key)
        XCTAssertTrue(CompactLayoutSetting.isEnabled(in: defaults))
        defaults.set(false, forKey: CompactLayoutSetting.key)
        XCTAssertFalse(CompactLayoutSetting.isEnabled(in: defaults))
        XCTAssertEqual(CompactLayoutSetting.key, "compactLayout", "a renamed key would drop everyone's choice")
    }

    func testTheSettingPicksTheDensity() {
        XCTAssertEqual(DashboardDensity.forCompactLayout(false), .regular)
        XCTAssertEqual(DashboardDensity.forCompactLayout(true), .compact)
    }

    /// Off, the dashboard keeps the spacing it had before Compact Layout existed.
    func testRegularKeepsTheExistingLayout() {
        let regular = DashboardDensity.regular
        XCTAssertFalse(regular.isCompact)
        XCTAssertEqual(regular.headerHeight, 24)
        XCTAssertEqual(regular.headerGap, 4)
        XCTAssertEqual(regular.cardTopPadding, 8)
        XCTAssertEqual(regular.cardBottomPadding, 10)
        XCTAssertEqual(regular.sectionSpacing, 14)
        XCTAssertEqual(regular.accountSpacing, 8)
        XCTAssertEqual(regular.captionGap, 4)
        XCTAssertEqual(regular.rowHeight, 22)
        XCTAssertEqual(regular.priorityRowHeight, 46)
        XCTAssertEqual(regular.prioritySectionSpacing, 12)
        XCTAssertFalse(regular.mergesCaptionIntoHeader(hasSiblingAccounts: false, hasRows: true))
    }

    func testCompactIsNeverLooserAndStaysOnTheSpacingScale() {
        let regular = DashboardDensity.regular, compact = DashboardDensity.compact
        let pairs: [(String, KeyPath<DashboardDensity, CGFloat>)] = [
            ("headerHeight", \.headerHeight), ("headerGap", \.headerGap), ("cardTopPadding", \.cardTopPadding),
            ("cardBottomPadding", \.cardBottomPadding), ("sectionSpacing", \.sectionSpacing),
            ("accountSpacing", \.accountSpacing), ("captionGap", \.captionGap), ("rowHeight", \.rowHeight),
            ("priorityRowHeight", \.priorityRowHeight), ("prioritySectionSpacing", \.prioritySectionSpacing),
        ]
        for (name, path) in pairs {
            XCTAssertLessThanOrEqual(compact[keyPath: path], regular[keyPath: path], name)
        }
        let gaps: [KeyPath<DashboardDensity, CGFloat>] = [
            \.headerGap, \.cardTopPadding, \.cardBottomPadding, \.sectionSpacing, \.accountSpacing, \.captionGap,
            \.prioritySectionSpacing,
        ]
        for path in gaps {
            XCTAssertTrue(Self.spacingScale.contains(compact[keyPath: path]), "\(path) is off the spacing scale")
        }
        XCTAssertLessThan(compact.sectionSpacing, regular.sectionSpacing)
        XCTAssertLessThan(compact.rowHeight, regular.rowHeight)
    }

    /// The text keeps its size, so every height must still hold it: a 12-point row line is about 15
    /// points tall, a provider's 16-point mark sits in its header, and a Priority row holds its 32-point ring.
    func testCompactStillHoldsItsText() {
        let compact = DashboardDensity.compact
        XCTAssertGreaterThanOrEqual(compact.rowHeight, 16)
        XCTAssertGreaterThanOrEqual(compact.headerHeight, 16 + 4)
        XCTAssertGreaterThanOrEqual(compact.priorityRowHeight, 32 + 6)
    }

    func testOnlyASoleAccountWithRowsMergesIntoItsProvidersLine() {
        let compact = DashboardDensity.compact
        XCTAssertTrue(compact.mergesCaptionIntoHeader(hasSiblingAccounts: false, hasRows: true))
        XCTAssertFalse(compact.mergesCaptionIntoHeader(hasSiblingAccounts: true, hasRows: true),
                       "siblings each keep their own caption and drag handle")
        XCTAssertFalse(compact.mergesCaptionIntoHeader(hasSiblingAccounts: false, hasRows: false),
                       "an account with no rows keeps its caption so its card isn't empty")
    }

    /// Alex's All Usage tab (Nov 28): nine providers, Claude with two accounts, Antigravity with no rows.
    /// On a 14-inch MacBook Pro at its default 1512 x 982 the panel may grow to 85% of the visible frame
    /// (`PanelGeometry.maximumHeight`): about 945 points with the Dock hidden, about 882 with a
    /// default-size Dock at the bottom. Regular scrolled; Compact fits both.
    func testAlexsNineProvidersFitOnA14InchDisplayOnlyWhenCompact() {
        let families: [[Int]] = [[1], [1, 1], [3], [0], [1], [1], [1], [1], [1]]
        let dockHidden = (945 * 0.85).rounded(.down)
        let dockAtBottom = (882 * 0.85).rounded(.down)
        XCTAssertGreaterThan(Self.panelHeight(families, .regular), dockHidden, "the regular layout scrolls, as in the screenshot")
        XCTAssertLessThanOrEqual(Self.panelHeight(families, .compact), dockHidden)
        XCTAssertLessThanOrEqual(Self.panelHeight(families, .compact), dockAtBottom)
    }

    /// The popover's height for these providers' row counts, mirroring `DashboardProviderSection`.
    private static func panelHeight(_ families: [[Int]], _ density: DashboardDensity) -> CGFloat {
        let captionHeight: CGFloat = 13 // a 10-point plan badge's line
        let chrome: CGFloat = 96 // the tab bar and the footer
        let contentInsets: CGFloat = 2 * 7
        let sections = families.map { rows -> CGFloat in
            let accounts = rows.map { count -> CGFloat in
                let merged = density.mergesCaptionIntoHeader(hasSiblingAccounts: rows.count > 1, hasRows: count > 0)
                let gap = density.isCompact && count == 0 ? 0 : density.captionGap
                return (merged ? 0 : captionHeight + gap) + CGFloat(count) * density.rowHeight
            }
            let card = accounts.reduce(0, +) + CGFloat(rows.count - 1) * density.accountSpacing
                + density.cardTopPadding + density.cardBottomPadding
            return density.headerHeight + density.headerGap + card
        }
        return sections.reduce(0, +) + CGFloat(families.count - 1) * density.sectionSpacing + contentInsets + chrome
    }
}
