import AppKit
import XCTest
@testable import Cairn

/// The Bars icon style: its fill math, which Priority-picked limits become bars, and a used-up limit's
/// empty track.
@MainActor
final class MenuBarBarsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let personal = Provider(id: "claude@1", kind: .claude, accountLabel: "Personal")
    private let chatGPT = Provider(id: "codex@1", kind: .codex, accountLabel: "ChatGPT")

    // MARK: Geometry

    func testZeroOrNegativeFractionDrawsNothing() {
        XCTAssertEqual(MenuBarBarGeometry.fill(trackW: 100, fraction: 0).fillW, 0)
        XCTAssertEqual(MenuBarBarGeometry.fill(trackW: 100, fraction: -0.5).fillW, 0)
    }

    func testFullFractionFillsTrackWithNoRemainder() {
        let fill = MenuBarBarGeometry.fill(trackW: 100, fraction: 1)
        XCTAssertEqual(fill.fillW, 100)
        XCTAssertEqual(fill.remainderW, 0)
        XCTAssertNil(fill.dividerX)
    }

    func testNearFullKeepsAVisibleTail() {
        let fill = MenuBarBarGeometry.fill(trackW: 100, fraction: 0.97)
        XCTAssertLessThan(fill.fillW, 100)
        XCTAssertGreaterThanOrEqual(fill.remainderW, 20, "the remainder is at least a fifth of the track")
        XCTAssertEqual(fill.dividerX, fill.fillW)
    }

    func testMidFractionIsNotQuantized() {
        XCTAssertEqual(MenuBarBarGeometry.visualFraction(0.5), 0.5, accuracy: 0.0001)
    }

    func testVisualFractionQuantizesNearFullInFifteenPercentSteps() {
        XCTAssertEqual(MenuBarBarGeometry.visualFraction(0.97), 0.85, accuracy: 0.0001)
        XCTAssertEqual(MenuBarBarGeometry.visualFraction(1), 1, accuracy: 0.0001)
        XCTAssertEqual(MenuBarBarGeometry.visualFraction(0), 0, accuracy: 0.0001)
        XCTAssertEqual(MenuBarBarGeometry.visualFraction(.nan), 0)
    }


    func testBarsRowCountEqualsMinMetricsAndCap() {
        XCTAssertEqual(MenuBarContent.maxBars, 5, "five 2pt rows fit an 18pt icon at 2x with visible gaps")
        for metricCount in [0, 1, 3, 4, 6] {
            let fractions = (0..<metricCount).map { Double($0 + 1) / 10 }
            let content = bars(fractions)
            let expected = min(metricCount, MenuBarContent.maxBars)
            XCTAssertEqual(content.bars.count, expected, "metrics=\(metricCount)")
            if expected == 0 {
                XCTAssertNil(MenuBarStripRenderer.image(for: content), "no-data stays the app-icon fallback")
            } else {
                let image = try! XCTUnwrap(MenuBarStripRenderer.image(for: content))
                XCTAssertEqual(image.size, NSSize(width: 18, height: 18), "metrics=\(metricCount)")
            }
        }
    }

    func testASingleMetricBarIsThickerThanTwoButStillAHorizontalPill() {
        let one = MenuBarBarsLayout.metrics(side: 18, count: 1)
        let two = MenuBarBarsLayout.metrics(side: 18, count: 2)
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual(two.count, 2)
        XCTAssertGreaterThan(one.trackH, two.trackH, "one metric stays thicker than two")
        XCTAssertLessThanOrEqual(
            one.trackH,
            one.paddedHeight * 0.6,
            "a single row must stay a horizontal bar, not a rounded square"
        )
        XCTAssertGreaterThanOrEqual(one.trackH, one.paddedHeight * 0.5)
        let topSlack = one.yOffset - one.pad
        let bottomSlack = one.paddedHeight - one.stackHeight - topSlack
        XCTAssertLessThanOrEqual(abs(bottomSlack - topSlack), 1, "the single row stays optically centered")
    }

    func testRowsAndGapsFillThePaddedHeightForTwoThroughFive() {
        for n in 2...MenuBarContent.maxBars {
            let layout = MenuBarBarsLayout.metrics(side: 18, count: n)
            XCTAssertEqual(layout.count, n)
            let topSlack = layout.yOffset - layout.pad
            let bottomSlack = layout.paddedHeight - layout.stackHeight - topSlack
            XCTAssertEqual(
                topSlack + layout.stackHeight + bottomSlack,
                layout.paddedHeight,
                "n=\(n): rows plus gaps plus split leftover must fill the padded height"
            )
            XCTAssertEqual(
                layout.stackHeight,
                CGFloat(n) * layout.trackH + CGFloat(max(0, n - 1)) * layout.gap,
                "n=\(n)"
            )
            XCTAssertLessThanOrEqual(abs(bottomSlack - topSlack), 1, "n=\(n): leftover split at most one point apart")
            XCTAssertGreaterThanOrEqual(topSlack, 0)
            XCTAssertGreaterThanOrEqual(bottomSlack, 0)
        }
    }

    // MARK: Which limits become bars

    func testBarsFollowTheShownLimitsInPriorityOrder() {
        let strip = content(.upToThree, account(personal, used("A", 99), used("C", 97)), account(chatGPT, used("B", 98)))
        XCTAssertEqual(strip.items.map(\.shortLabel), ["A", "B", "C"])
        XCTAssertEqual(strip.bars, [0.99, 0.98, 0.97])
    }

    func testBarsAreCappedAtFiveWhenSixLimitsShow() {
        let strip = content(.upToFive, account(personal, used("A", 99), used("B", 98), used("C", 97), used("D", 96), used("E", 95)))
        XCTAssertEqual(strip.items.count, 5)
        XCTAssertEqual(strip.bars, [0.99, 0.98, 0.97, 0.96, 0.95])

        let sixItems = (0..<6).map { idx -> MenuBarContent.Item in
            item("claude.\(idx)", "L\(idx)", "\(99 - idx)%", bar: Double(99 - idx) / 100)
        }
        let six = MenuBarContent(items: sixItems, style: .bars)
        XCTAssertEqual(six.bars.count, MenuBarContent.maxBars)
        XCTAssertEqual(six.bars, [0.99, 0.98, 0.97, 0.96, 0.95])
    }

    func testBarsNeverReachPastTheMaxItemsSetting() {
        let strip = content(.upToTwo, account(personal, used("A", 99), used("B", 98), used("C", 97)))
        XCTAssertEqual(strip.bars, [0.99, 0.98])
    }

    func testAPinnedLimitWithoutABoundHasNoBarAndGivesUpNoSlot() {
        let provider = Provider(id: "openrouter", kind: .openrouter)
        let descriptor = WidgetDescriptor.values(key: "balance", provider: provider, title: "Balance")
        var data = descriptor.sample
        data.values = [MetricValue(number: 12, kind: .dollars)]
        let balance = DashboardAccount(provider: provider, lines: [DashboardLine(descriptor: descriptor, data: data)])
        let board = PriorityBoard.make(accounts: [balance, account(personal, used("Low", 95))], pinned: [descriptor.id], now: now)

        let strip = MenuBarContentBuilder.build(board: board, limit: .upToThree, alwaysShows: true)
        XCTAssertEqual(strip.items.map(\.id), [descriptor.id, "claude@1.Low"])
        XCTAssertNil(strip.items[0].barFraction)
        XCTAssertEqual(strip.bars, [0.95])
    }

    func testBarsFollowTheDashboardsProviderOrderNotTheUrgencyRanking() {
        let personalFirst = [account(personal, used("Low", 95)), account(chatGPT, used("Critical", 99))]
        let text = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: personalFirst, now: now), limit: .upToFive)
        XCTAssertEqual(text.items.map(\.id), ["codex@1.Critical", "claude@1.Low"], "the Text strip keeps ranking by urgency")

        let bars = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: personalFirst, now: now), limit: .upToFive, style: .bars)
        XCTAssertEqual(bars.items.map(\.id), ["claude@1.Low", "codex@1.Critical"])
        XCTAssertEqual(bars.bars, [0.95, 0.99])
        XCTAssertEqual(bars.style, .bars)

        let reordered = Array(personalFirst.reversed())
        let after = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: reordered, now: now), limit: .upToFive, style: .bars)
        XCTAssertEqual(after.items.map(\.id), ["codex@1.Critical", "claude@1.Low"], "a reorder in the popover reorders the bars")
        XCTAssertEqual(after.bars, [0.99, 0.95])
    }

    func testBarsKeepAnAccountsMetricsInTheirDashboardOrderAcrossSections() {
        let accounts = [account(personal, used("Session", 95), used("Weekly", 100)), account(chatGPT, used("Credits", 99))]
        let board = PriorityBoard.make(accounts: accounts, now: now)
        let strip = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: true, style: .bars)
        XCTAssertEqual(strip.items.map(\.id), ["claude@1.Session", "claude@1.Weekly", "codex@1.Credits"], "used up limits sort into place too")
        XCTAssertEqual(strip.bars, [0.95, 0, 0.99])
    }

    func testBarsOrderingStillHonorsTheCapWithoutPaddingRows() {
        let accounts = [account(personal, used("A", 96), used("B", 97)), account(chatGPT, used("C", 99), used("D", 98))]
        let strip = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: accounts, now: now), limit: .upToThree, style: .bars)
        XCTAssertEqual(strip.items.count, 3)
        XCTAssertEqual(strip.bars.count, 3, "one bar per picked metric, none empty")
        XCTAssertEqual(strip.items.map(\.id), ["claude@1.B", "codex@1.C", "codex@1.D"], "the three most urgent, drawn in dashboard order")
    }

    func testBarsAreCappedAtFourMetricsWithNoEmptyPaddingRowsWhenLimitIsUpToFour() {
        let accounts = [
            account(personal, used("A", 95), used("B", 96), used("C", 97)),
            account(chatGPT, used("D", 98), used("E", 99))
        ]
        let strip = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: accounts, now: now), limit: .upToFour, style: .bars)
        XCTAssertEqual(strip.items.count, 4)
        XCTAssertEqual(strip.bars.count, 4, "one bar per picked metric, exactly four")
        XCTAssertEqual(strip.items.map(\.id), ["claude@1.B", "claude@1.C", "codex@1.D", "codex@1.E"], "the four most urgent, drawn in dashboard order")
    }

    func testBarsOrderingRespectsHiddenOrOmittedMetrics() {
        let session = used("Session", 95), weekly = used("Weekly", 96)
        let credits = used("Credits", 99), monthly = used("Monthly", 97), daily = used("Daily", 98)
        let descriptors = [(personal, [session, weekly]), (chatGPT, [credits, monthly, daily])].flatMap { provider, metrics in
            metrics.map { WidgetDescriptor(provider: provider, key: $0.title, metricLabel: $0.title, sample: $0) }
        }
        let layout = LayoutStore(registry: WidgetRegistry(providers: [personal, chatGPT], descriptors: descriptors), defaults: isolatedDefaults())
        func strip() -> MenuBarContent {
            let families = DashboardFamily.make(groups: layout.displayGroups) { DashboardLine(descriptor: $0, data: $0.sample) }
            let board = PriorityBoard.make(accounts: families.flatMap(\.accounts), now: now)
            return MenuBarContentBuilder.build(board: board, limit: .upToFour, style: .bars)
        }

        XCTAssertEqual(strip().items.map(\.id), ["claude@1.Weekly", "codex@1.Credits", "codex@1.Monthly", "codex@1.Daily"])

        XCTAssertTrue(layout.setMetric("codex@1.Credits", shown: false))
        let hidden = strip()
        XCTAssertEqual(
            hidden.items.map(\.id),
            ["claude@1.Session", "claude@1.Weekly", "codex@1.Monthly", "codex@1.Daily"],
            "the hidden limit is skipped and the next most urgent takes its bar, in the popover's order"
        )
        XCTAssertEqual(hidden.bars, [0.95, 0.96, 0.97, 0.98])
    }

    func testBarsFollowShowUsageAs() {
        var left = used("Weekly", 80)
        left.displayMode = .remaining
        XCTAssertEqual(content(.upToOne, account(personal, left)).bars, [0.2])
    }

    func testNothingToShowHasNoBarsAndFallsBackToTheAppIcon() {
        var strip = content(.upToThree, account(personal, used("Quiet", 10)))
        strip.style = .bars
        XCTAssertTrue(strip.bars.isEmpty)
        XCTAssertNil(MenuBarStripRenderer.image(for: strip), "the status item falls back to the app icon")

        let iconOnly = MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: [account(personal, used("Low", 95))], now: now), limit: .iconOnly, style: .bars)
        XCTAssertEqual(iconOnly.style, .bars, "iconOnly preserves the chosen style")
        XCTAssertNil(MenuBarStripRenderer.image(for: iconOnly))

        let unbounded = MenuBarContent(items: [item("cursor.credits", "Credits", "$12", bar: nil)], style: .bars)
        XCTAssertNil(MenuBarStripRenderer.image(for: unbounded), "a strip of limits with no bound has nothing to draw as bars")
    }

    func testAnUpdateWithNoBarsStillDotsTheAppIcon() throws {
        let image = try XCTUnwrap(MenuBarStripRenderer.image(for: MenuBarContent(items: [], updateAvailable: true, style: .bars)))
        XCTAssertEqual(image.size, MenuBarStripRenderer.appIcon.size)
    }

    // MARK: Used up

    func testAUsedUpWeeklyAllowanceIsAnEmptyBarWhicheverWayUsageShows() {
        for mode in WidgetDisplayMode.allCases {
            var weekly = used("Weekly", 100)
            weekly.displayMode = mode
            var session = used("Session", 95)
            session.displayMode = mode
            let strip = content(.upToFive, alwaysShows: true, account(personal, session, weekly))
            XCTAssertEqual(strip.items.map(\.shortLabel), ["Session", "Weekly"], "\(mode)")
            XCTAssertEqual(strip.items.last?.barFraction, 0, "\(mode): a used-up allowance keeps its slot as an empty track")
            XCTAssertEqual(strip.bars.count, 2, "\(mode)")
        }
    }

    func testUsedUpStaysOutOfTheBarsWithAlwaysShowOff() {
        let strip = content(.upToFive, account(personal, used("Weekly", 100), used("Session", 95)))
        XCTAssertEqual(strip.items.map(\.shortLabel), ["Session"])
        XCTAssertEqual(strip.bars, [0.95])
    }

    func testAUsedUpRowsRingIsAnEmptyTrack() {
        for mode in WidgetDisplayMode.allCases {
            var weekly = used("Weekly", 100)
            weekly.displayMode = mode
            let board = PriorityBoard.make(accounts: [account(personal, weekly)], now: now)
            XCTAssertEqual(board.usedUp.map(\.barFraction), [0], "\(mode)")
        }
        let low = PriorityBoard.make(accounts: [account(personal, used("Low", 95))], now: now)
        XCTAssertEqual(low.attention.map(\.barFraction), [0.95], "a limit that isn't used up fills as its bar does")
    }

    func testAnEmptyBarIsTrackOnlyNotAFadedMark() throws {
        let empty = try XCTUnwrap(MenuBarStripRenderer.image(for: MenuBarContent(items: [item("claude.weekly", "Weekly", "0%", bar: 0)], style: .bars)))
        let full = try XCTUnwrap(MenuBarStripRenderer.image(for: MenuBarContent(items: [item("claude.weekly", "Weekly", "100%", bar: 1)], style: .bars)))
        XCTAssertEqual(empty.size, full.size, "an empty bar takes the same room as a full one")
        XCTAssertTrue(empty.isTemplate)
        let emptyAlpha = try maxAlpha(of: empty)
        XCTAssertGreaterThan(emptyAlpha, 0, "the track is drawn")
        XCTAssertLessThan(emptyAlpha, 80, "nothing but the faint track is drawn")
        XCTAssertGreaterThan(try maxAlpha(of: full), 200)
    }

    func testBarsAreOneSquareIconWhateverTheCount() throws {
        let one = try XCTUnwrap(MenuBarStripRenderer.image(for: bars([0.5])))
        let four = try XCTUnwrap(MenuBarStripRenderer.image(for: bars([0.5, 0.2, 0, 1])))
        XCTAssertEqual(one.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(four.size, one.size)
        XCTAssertEqual(four.accessibilityDescription, bars([0.5, 0.2, 0, 1]).accessibilityText)
    }

    func testTheStyleChangeReachesTheStatusItem() {
        var shown: [MenuBarContent] = []
        var gate = StatusItemController.StripGate()
        let barsStyle = bars([0.5])
        let textStyle = MenuBarContent(items: barsStyle.items)
        gate.show(textStyle, using: { shown.append($0) })
        gate.show(barsStyle, using: { shown.append($0) })
        gate.show(barsStyle, using: { shown.append($0) })
        XCTAssertEqual(shown.map(\.style), [.text, .bars])
    }

    // MARK: Setting

    func testTheIconStyleDefaultsToTextAndSurvivesARelaunch() {
        let defaults = isolatedDefaults()
        XCTAssertEqual(WidgetDataStore.forTesting([], defaults: defaults).menuBarStyle, .text)
        WidgetDataStore.forTesting([], defaults: defaults).menuBarStyle = .bars
        XCTAssertEqual(WidgetDataStore.forTesting([], defaults: defaults).menuBarStyle, .bars)
        XCTAssertEqual(MenuBarStyle.allCases.map(\.label), ["Text", "Bars"])
    }

    func testBarsListEverySectionWhateverTheSavedToggleSaysAndOtherStylesKeepIt() {
        let defaults = isolatedDefaults()
        let store = WidgetDataStore.forTesting([], defaults: defaults)
        XCTAssertFalse(store.menuBarAlwaysShows)
        XCTAssertFalse(store.menuBarListsEverySection)

        store.menuBarStyle = .bars
        XCTAssertTrue(store.menuBarListsEverySection, "the Bars icon treats Always Show in Menu Bar as on")
        XCTAssertFalse(store.menuBarAlwaysShows, "the saved value is left as the user set it")
        XCTAssertFalse(WidgetDataStore.forTesting([], defaults: defaults).menuBarAlwaysShows, "and is not written over")

        store.menuBarStyle = .text
        XCTAssertFalse(store.menuBarListsEverySection, "back in Text, the user's own off applies again")
        store.menuBarAlwaysShows = true
        XCTAssertTrue(store.menuBarListsEverySection)
        store.menuBarStyle = .bars
        store.menuBarStyle = .text
        XCTAssertTrue(store.menuBarAlwaysShows, "a stored on survives a trip through Bars")
    }

    func testThePreviewDrawsTheChosenStyle() throws {
        let sample = PriorityIconsPreview.sample(limit: .upToFive, style: .bars)
        XCTAssertEqual(sample.style, .bars)
        XCTAssertEqual(sample.bars.count, 5)
        let image = try XCTUnwrap(MenuBarStripRenderer.image(for: sample))
        XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(PriorityIconsPreview.sample(limit: .upToFive).style, .text)
    }

    // MARK: Invariants

    private func balanceAccount() -> (account: DashboardAccount, id: String) {
        let provider = Provider(id: "openrouter", kind: .openrouter)
        let descriptor = WidgetDescriptor.values(key: "balance", provider: provider, title: "Balance")
        var data = descriptor.sample
        data.values = [MetricValue(number: 12, kind: .dollars)]
        return (DashboardAccount(provider: provider, lines: [DashboardLine(descriptor: descriptor, data: data)]), descriptor.id)
    }

    /// A pinned balance has no bound, so in Bars it must not take the only slot and leave the icon bar-less.
    func testAPinnedLimitWithoutABoundNeverCrowdsOutTheBars() throws {
        let (balance, balanceID) = balanceAccount()
        let board = PriorityBoard.make(accounts: [balance, account(personal, used("Low", 95))], pinned: [balanceID], now: now)

        let strip = MenuBarContentBuilder.build(board: board, limit: .upToOne, style: .bars)
        XCTAssertEqual(strip.items.map(\.id), ["claude@1.Low"])
        XCTAssertEqual(strip.bars, [0.95])
        XCTAssertNotNil(MenuBarStripRenderer.image(for: strip))
        XCTAssertEqual(strip.overflow, 0, "a limit with no bar is not a hidden bar")

        let text = MenuBarContentBuilder.build(board: board, limit: .upToOne, alwaysShows: true)
        XCTAssertEqual(text.items.map(\.id), [balanceID], "the Text strip still lists the pinned balance first")
    }

    /// The Bars icon lists every section on its own, whatever the caller passes for Always Show.
    func testTheBarsBuilderListsEverySectionWithoutBeingToldTo() {
        let board = PriorityBoard.make(accounts: [account(personal, used("Low", 95), used("Weekly", 100))], now: now)
        let plain = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: false, style: .bars)
        let forced = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: true, style: .bars)
        XCTAssertEqual(plain, forced)
        XCTAssertEqual(plain.items.map(\.id), ["claude@1.Low", "claude@1.Weekly"], "the used-up limit keeps its empty track")
        XCTAssertEqual(plain.bars, [0.95, 0])
        let text = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: false)
        XCTAssertEqual(text.items.map(\.id), ["claude@1.Low"], "Text with Always Show off still hides it")
    }

    /// Switching styles on one board keeps the same limits and changes only the drawing order.
    func testSwitchingStylesKeepsTheSameLimits() {
        let accounts = [account(personal, used("Low", 95)), account(chatGPT, used("Critical", 99), used("Weekly", 100))]
        let board = PriorityBoard.make(accounts: accounts, now: now)
        let text = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: true, style: .text)
        let bars = MenuBarContentBuilder.build(board: board, limit: .upToFive, alwaysShows: false, style: .bars)
        XCTAssertEqual(Set(text.items.map(\.id)), Set(bars.items.map(\.id)))
        XCTAssertEqual(bars.items.map(\.id), ["claude@1.Low", "codex@1.Critical", "codex@1.Weekly"])
    }

    /// Adding an account puts its bars last, removing one drops only its bars, and the rest keep their order.
    func testAddingAndRemovingAnAccountKeepsTheOthersBarsInPlace() {
        let third = Provider(id: "cursor@1", kind: .cursor, accountLabel: "Work")
        func ids(_ accounts: [DashboardAccount]) -> [String] {
            MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: accounts, now: now), limit: .upToFive, style: .bars).items.map(\.id)
        }
        let first = account(personal, used("A", 96))
        let second = account(chatGPT, used("B", 99))
        XCTAssertEqual(ids([first, second]), ["claude@1.A", "codex@1.B"])
        XCTAssertEqual(ids([first, second, account(third, used("C", 97))]), ["claude@1.A", "codex@1.B", "cursor@1.C"])
        XCTAssertEqual(ids([second]), ["codex@1.B"])
        XCTAssertEqual(ids([]), [])
    }

    /// The saved Always Show choice never changes while Bars is on, across a relaunch too.
    func testAlwaysShowAndBarsPersistIndependentlyAcrossARelaunch() {
        let defaults = isolatedDefaults()
        let first = WidgetDataStore.forTesting([], defaults: defaults)
        first.menuBarAlwaysShows = true
        first.menuBarStyle = .bars
        let relaunched = WidgetDataStore.forTesting([], defaults: defaults)
        XCTAssertEqual(relaunched.menuBarStyle, .bars)
        XCTAssertTrue(relaunched.menuBarAlwaysShows, "the hidden toggle keeps what the user last set")
        XCTAssertTrue(relaunched.menuBarListsEverySection)
        relaunched.menuBarStyle = .text
        XCTAssertTrue(relaunched.menuBarListsEverySection)
        relaunched.menuBarAlwaysShows = false
        XCTAssertFalse(relaunched.menuBarListsEverySection)
    }

    // MARK: Helpers

    private func used(_ title: String, _ used: Double) -> WidgetData {
        WidgetData(title: title, kind: .percent, used: used, limit: 100)
    }

    private func account(_ provider: Provider, _ lines: WidgetData...) -> DashboardAccount {
        DashboardAccount(provider: provider, lines: lines.map { data in
            DashboardLine(
                descriptor: WidgetDescriptor(provider: provider, key: data.title, metricLabel: data.title, sample: data),
                data: data
            )
        })
    }

    private func content(_ limit: MenuBarLimit, alwaysShows: Bool = false, _ accounts: DashboardAccount...) -> MenuBarContent {
        MenuBarContentBuilder.build(board: PriorityBoard.make(accounts: accounts, now: now), limit: limit, alwaysShows: alwaysShows)
    }

    private func item(_ id: String, _ label: String, _ value: String, bar: Double?) -> MenuBarContent.Item {
        MenuBarContent.Item(
            id: id,
            provider: Provider(id: String(id.prefix { $0 != "." }), kind: .claude),
            label: label,
            shortLabel: label,
            value: value,
            barFraction: bar
        )
    }

    private func bars(_ fractions: [Double]) -> MenuBarContent {
        MenuBarContent(
            items: fractions.enumerated().map { item("claude.\($0.offset)", "Limit", "\(Int($0.element * 100))%", bar: $0.element) },
            style: .bars
        )
    }

    private func maxAlpha(of image: NSImage) throws -> UInt8 {
        let width = Int((image.size.width * 2).rounded(.up))
        let height = Int((image.size.height * 2).rounded(.up))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }.max() ?? 0
    }
}
