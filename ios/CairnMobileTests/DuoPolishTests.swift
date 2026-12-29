import SwiftUI
import XCTest
@testable import CairnMobile

final class DuoPolishTests: XCTestCase {
    func testHingeNudgeRestsWhenClosedOrFlatAndPeaksHalfway() {
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: nil, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 90, reduceMotion: true)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: .nan, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 0, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 180, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: -30, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 270, reduceMotion: false)), 0, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 90, reduceMotion: false)), Double(HingeNudge.peak), accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 45, reduceMotion: false)), Double(HingeNudge.peak) / 2, accuracy: 0.001)
        XCTAssertEqual(Double(HingeNudge.titleOffset(degrees: 135, reduceMotion: false)), Double(HingeNudge.peak) / 2, accuracy: 0.001)
    }

    func testTabletopStacksSummaryOverControls() {
        XCTAssertEqual(TabletopPane.verticalOrder, [.summary, .controls])
        XCTAssertFalse(TabletopPane.summary.allowsInteractiveControls)
        XCTAssertTrue(TabletopPane.controls.allowsInteractiveControls)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .tabletop), .vertical)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .book), .horizontal)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .regular), .horizontal)
        XCTAssertEqual(LayoutBreakpoint.arrangementAxis(for: .compact), .horizontal)
    }

    func testAccessibilityTextUsesOneAggregateColumn() {
        XCTAssertEqual(AggregateColumns.count(proposed: 3, accessibilitySize: true), 1)
        XCTAssertEqual(AggregateColumns.count(proposed: 3, accessibilitySize: false), 3)
        XCTAssertEqual(AggregateColumns.count(proposed: 0, accessibilitySize: false), 1)
    }

    func testEmptyStatesDistinguishSignInRestrictedAndUnavailable() {
        let signedOut = UsageSyncReader.accountMessage(for: .noAccount) ?? ""
        let restricted = UsageSyncReader.accountMessage(for: .restricted) ?? ""
        let unavailable = "iCloud is temporarily unavailable. Cairn will try again when you reopen it, or tap Refresh."

        let signedOutReading = DashboardReading.resolve(
            hasContent: false, isLoading: false, isOffline: false, lastError: signedOut, didRefresh: true
        )
        XCTAssertEqual(signedOutReading, .signedOut(signedOut))
        XCTAssertEqual(signedOutReading.empty?.title, "Sign In to iCloud")
        XCTAssertEqual(signedOutReading.empty?.symbol, "person.icloud")

        let restrictedReading = DashboardReading.resolve(
            hasContent: false, isLoading: true, isOffline: false, lastError: restricted, didRefresh: true
        )
        XCTAssertEqual(restrictedReading.empty?.title, "iCloud Restricted")
        XCTAssertEqual(restrictedReading.empty?.symbol, "lock.icloud")

        let unavailableReading = DashboardReading.resolve(
            hasContent: false, isLoading: false, isOffline: false, lastError: unavailable, didRefresh: true
        )
        XCTAssertEqual(unavailableReading.empty?.title, "iCloud Unavailable")

        let waitingWhileRefreshing = DashboardReading.resolve(
            hasContent: false, isLoading: true, isOffline: false, lastError: nil, didRefresh: true
        )
        XCTAssertEqual(waitingWhileRefreshing, .waiting)
        XCTAssertEqual(waitingWhileRefreshing.empty?.title, DashboardCopy.waitingForYourMacs)

        XCTAssertEqual(
            DashboardReading.resolve(hasContent: false, isLoading: true, isOffline: false, lastError: nil, didRefresh: false),
            .initialLoad
        )
        XCTAssertEqual(
            DashboardReading.resolve(
                hasContent: true, isLoading: false, isOffline: true,
                lastError: "Cairn is offline. Showing the last reading from iCloud.", didRefresh: true
            ),
            .ready
        )
    }

    func testAccountSpeechIncludesThePlanAndDropsBlankLabels() {
        XCTAssertEqual(
            AccountSpeech.label(provider: "Claude", account: "Personal", plan: "Max"),
            "Claude, Personal, Max"
        )
        XCTAssertEqual(AccountSpeech.label(provider: "Cursor", account: "", plan: "Pro"), "Cursor, Pro")
        XCTAssertEqual(AccountSpeech.label(provider: "Cursor", account: nil, plan: nil), "Cursor")
    }

    func testAcrossYourMacsUsesASolidCardWhenTransparencyOrContrastIsReduced() {
        XCTAssertFalse(AggregateSurface.usesSolid(reduceTransparency: false, increaseContrast: false))
        XCTAssertTrue(AggregateSurface.usesSolid(reduceTransparency: true, increaseContrast: false))
        XCTAssertTrue(AggregateSurface.usesSolid(reduceTransparency: false, increaseContrast: true))
        XCTAssertTrue(AggregateSurface.usesSolid(reduceTransparency: true, increaseContrast: true))
    }

    func testSeverityColorsHoldContrastOnTheirAppearance() {
        XCTAssertEqual(
            ContrastRatio.ratio(SRGB(r: 1, g: 1, b: 1), on: SRGB(r: 0, g: 0, b: 0)),
            21,
            accuracy: 0.05
        )
        for dark in [false, true] {
            let field = dark ? SeverityPalette.darkElevated : SRGB(r: 1, g: 1, b: 1)
            let card = dark ? SeverityPalette.darkElevated : SeverityPalette.lightCard
            for color in [
                SeverityPalette.warning(dark: dark),
                SeverityPalette.critical(dark: dark),
                SeverityPalette.positive(dark: dark),
            ] {
                XCTAssertGreaterThanOrEqual(ContrastRatio.ratio(color, on: field), SeverityPalette.textMinimum)
                XCTAssertGreaterThanOrEqual(ContrastRatio.ratio(color, on: card), SeverityPalette.textMinimum)
            }
        }
    }

    func testProviderGlyphsClearTheWashInBothAppearances() {
        for kind in ProviderMarkStyle.kinds + ["unknown"] {
            let base = ProviderMarkStyle.components(for: kind)
            for dark in [false, true] {
                let surface = dark ? MarkContrast.darkSurface : MarkContrast.lightSurface
                let fill = MarkContrast.mix(base, onto: surface, amount: MarkContrast.washOpacity)
                let glyph = MarkContrast.glyph(base, dark: dark)
                XCTAssertGreaterThanOrEqual(
                    ContrastRatio.ratio(glyph, on: fill),
                    MarkContrast.minimumRatio,
                    "\(kind) dark=\(dark)"
                )
            }
        }
        let ollama = ProviderMarkStyle.components(for: "ollama")
        XCTAssertGreaterThan(MarkContrast.glyph(ollama, dark: true).r, ollama.r)
    }

    func testWidgetCopyHasNoTypographicDashAndNamesMissingDays() {
        XCTAssertEqual(WidgetFormat.noData, "No Data")
        XCTAssertEqual(WidgetFormat.last30, "Last 30 Days")
        XCTAssertEqual(WidgetFormat.dayValue(nil, mode: .cost), "No Data")
        XCTAssertEqual(WidgetFormat.dayValue(nil, mode: .tokens), "No Data")
        let empty = WidgetUsage(
            today: nil, yesterday: nil, last30Spend: nil, last30Tokens: 0, trend: [], partial: false, fetchedAt: Date()
        )
        XCTAssertEqual(WidgetFormat.last30Value(empty, mode: .cost), "No Data")
        XCTAssertEqual(WidgetFormat.last30Value(empty, mode: .tokens), UsageFormat.tokens(0))
        XCTAssertNotEqual(WidgetFormat.last30Value(empty, mode: .tokens), WidgetFormat.noData)
        XCTAssertFalse(WidgetFormat.noData.contains("-"))

        var strings = WidgetNotice.allCases.flatMap { [$0.text, $0.shortLabel] }
        strings.append(contentsOf: [
            DashboardCopy.waitingForYourMacs,
            DashboardCopy.publishFromMac,
            WidgetPrivacy.hiddenLabel,
            WidgetGalleryCopy.acrossYourMacs,
            WidgetGalleryCopy.priorityBars,
            "Sign In to iCloud",
            "iCloud Restricted",
            "iCloud Unavailable",
            UsageSyncReader.accountMessage(for: .noAccount) ?? "",
            UsageSyncReader.accountMessage(for: .restricted) ?? "",
            UsageSyncReader.accountMessage(for: .temporarilyUnavailable) ?? "",
            "No Mac Selected",
            "Choose a Mac to see its Priority list and All Usage meters.",
            "Waiting for a Mac to publish usage.",
            "None of your accounts report a limit yet.",
            "This Mac hasn’t published any accounts yet.",
            "Waiting for the first reading from this Mac.",
            "Nothing is running out.",
            "Waiting for Usage",
            "No weekly allowance",
            "Shows meters",
            "Collapses meters",
            "Totals are incomplete",
            "Cairn is offline. Showing the last reading from iCloud.",
            "Cairn couldn’t reach iCloud. Check your connection, then tap Refresh.",
            UsageSyncError.missingEntitlement.errorDescription ?? "",
            UsageSyncReader.unreadableMessage,
            UsageSyncReader.accountMessage(for: .couldNotDetermine) ?? "",
            UsageSyncReader.accountMessage(for: .temporarilyUnavailable) ?? "",
        ])
        for text in strings {
            XCTAssertFalse(text.contains("\u{2014}"), text)
            XCTAssertFalse(text.contains("\u{2013}"), text)
            XCTAssertFalse(text.contains("'"), text)
            XCTAssertFalse(text.contains("..."), text)
            XCTAssertFalse(text.contains("!"), text)
            XCTAssertFalse(text.isEmpty, text)
        }
        XCTAssertEqual(WidgetNotice.waitingForMacs.text, "Waiting for Your Macs")
        XCTAssertEqual(WidgetNotice.signedOut.text, "Sign In to iCloud")
        XCTAssertEqual(WidgetNotice.allClear.text, "All Clear")
        XCTAssertEqual(WidgetNotice.unreachable.text, "Can’t Reach iCloud")
    }

    func testWidgetGalleryCopyCountsTheBarsTheGeometryAllows() {
        XCTAssertEqual(BarGeometry.maxBars, 5, "the gallery copy says five bars; keep it in sync")
        XCTAssertEqual(WidgetGalleryCopy.priorityBars, "Up to five usage bars, including an empty track when a weekly allowance is used up.")
        XCTAssertEqual(WidgetGalleryCopy.acrossYourMacs, "Today, yesterday, and the last 30 days, summed from the Macs you publish.")
        XCTAssertFalse(WidgetGalleryCopy.priorityBars.localizedCaseInsensitiveContains("four"))
    }

    func testStaleBarsStayInTheSpokenLabelAndUsageRedactsEverywhere() {
        let entry = BarsEntry(
            date: Date(), deviceName: "Studio",
            bars: [WidgetBar(id: "a", title: "Weekly", providerName: "Claude", fraction: 0.5, isEmptyTrack: false)],
            notice: nil, stale: true
        )
        XCTAssertEqual(entry.accessibility(includingAge: nil), entry.accessibility)
        XCTAssertEqual(entry.accessibility(includingAge: "2 days ago"), entry.accessibility + ", updated 2 days ago")
        let fresh = BarsEntry(date: Date(), deviceName: "Studio", bars: entry.bars, notice: nil, stale: false)
        XCTAssertEqual(fresh.accessibility(includingAge: "2 days ago"), fresh.accessibility)
        XCTAssertTrue(WidgetPrivacy.redactsUsage)
        XCTAssertEqual(WidgetPrivacy.hiddenLabel, "Usage hidden")
    }

    func testStaleBarsReportWhenTheReadingWasTaken() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let taken = now.addingTimeInterval(-3 * 3600)
        let bars = [WidgetBar(id: "a", title: "Weekly", providerName: "Claude", fraction: 0.5, isEmptyTrack: false)]
        let stale = BarsEntry(date: now, deviceName: nil, bars: bars, notice: nil, stale: true, fetchedAt: taken)
        XCTAssertEqual(stale.dataDate, taken)
        let fresh = BarsEntry(date: now, deviceName: nil, bars: bars, notice: nil, stale: false)
        XCTAssertEqual(fresh.dataDate, now)
    }

    func testPriorityRingDrawsNoArcAtZero() {
        XCTAssertFalse(PriorityRing.drawsArc(for: 0))
        XCTAssertFalse(PriorityRing.drawsArc(for: -0.2))
        XCTAssertTrue(PriorityRing.drawsArc(for: 0.01))
        XCTAssertTrue(PriorityRing.drawsArc(for: 1))
    }

    func testPriorityRingMarkIsHalfTheRing() {
        XCTAssertEqual(PriorityRing.markSide(for: 36), 18)
        XCTAssertEqual(PriorityRing.markSide(for: 64), 32)
        XCTAssertEqual(PriorityRing.markSide(for: 45), 23)
    }

    func testStatusBannerToneColors() {
        XCTAssertNotEqual(StatusTone.warning.color(dark: false), StatusTone.warning.color(dark: true))
        XCTAssertEqual(StatusTone.offline.color(dark: false), StatusTone.offline.color(dark: true))
    }

    #if DEBUG
    func testDebugLaunchArgumentsKeepTheirNames() {
        XCTAssertEqual(SampleUsage.argument, "-CairnSampleData")
        XCTAssertEqual(CairnDebugLaunch.layoutArgument, "-CairnLayout")
        XCTAssertEqual(CairnDebugLaunch.sampleTabArgument, "-CairnSampleTab")
        XCTAssertEqual(CairnDebugLaunch.sampleStateArgument, "-CairnSampleState")
    }

    @MainActor
    func testDebugScenesMapOntoDashboardReading() {
        let model = UsageCloudModel(watchesAccount: false)
        model.applyDebugScene(.signedOut)
        XCTAssertEqual(model.dashboardReading.empty?.title, "Sign In to iCloud")
        model.applyDebugScene(.loading)
        XCTAssertEqual(model.dashboardReading, .initialLoad)
        model.applyDebugScene(.empty)
        XCTAssertEqual(model.dashboardReading, .waiting)
    }
    #endif
}
