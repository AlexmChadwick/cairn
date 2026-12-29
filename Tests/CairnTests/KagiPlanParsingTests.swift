import XCTest
@testable import Cairn

/// Plan names and yearly terms on Kagi's billing page, as hand-written fixtures. Yearly plans
/// are common, and the live wording is still unverified, so these pin the edges the parser tolerates.
final class KagiPlanParsingTests: XCTestCase {
    private func map(_ html: String) throws -> ProviderUsage {
        try KagiUsageMapper.mapBilling(html)
    }

    private func searchesCap(_ usage: ProviderUsage) -> Double? {
        for line in usage.lines {
            if case .progress(KagiUsageMapper.searchesLabel, _, let limit, _, _, _) = line { return limit }
        }
        return nil
    }

    /// A yearly price that also quotes its monthly equivalent is still yearly, and the monthly
    /// figure must not become the price anchor.
    func testAYearlyPriceQuotingItsMonthlyEquivalentStaysYearly() throws {
        let usage = try map("""
        <p>Current Plan Starter $100 per year ($8.33 per month)</p>
        <p>Total searches this period 42</p>
        """)
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(searchesCap(usage), 3600)
    }

    /// With no plan heading, a Switch Plan list's later monthly price must not rename the plan.
    func testALaterMonthlyPriceDoesNotOverrideAnEarlierYearlyOne() throws {
        let usage = try map("""
        <p>Total searches this period 42</p>
        <p>Starter $100 per year</p>
        <p>Switch Plan Professional $25 (+tax) per month</p>
        """)
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(searchesCap(usage), 3600)
    }

    /// The reverse order: a monthly plan whose page later mentions a yearly option stays monthly.
    func testALaterYearlyPriceDoesNotMakeAMonthlyPlanYearly() throws {
        let usage = try map("""
        <p>Total searches this period 42</p>
        <p>Starter $10 (+tax) per month</p>
        <p>Switch to yearly: Starter $100 per year</p>
        """)
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(searchesCap(usage), 300)
    }

    func testSlashFormsAndAnyCasingOfThePeriodAreRead() throws {
        for term in ["$100 / year", "$100/year", "$100 PER YEAR", "$100 Per Annum"] {
            let usage = try map("<p>Total searches this period 42</p><p>Starter \(term)</p>")
            XCTAssertEqual(usage.plan, "Starter", term)
            XCTAssertEqual(searchesCap(usage), 3600, term)
        }
        for term in ["$10 / month", "$10/month", "$10 PER MONTH"] {
            let usage = try map("<p>Total searches this period 42</p><p>Starter \(term)</p>")
            XCTAssertEqual(usage.plan, "Starter", term)
            XCTAssertEqual(searchesCap(usage), 300, term)
        }
    }

    /// A shouted or lowercased plan word reads as the usual "Starter"; other words keep the page's casing.
    func testKnownPlanWordsAreCapitalizedAndOthersKeepTheirCasing() throws {
        XCTAssertEqual(try map("<p>STARTER $10 per month</p><p>Account balance $1.00</p>").plan, "Starter")
        XCTAssertEqual(try map("<p>professional $25 per month</p><p>Account balance $1.00</p>").plan, "Professional")
        XCTAssertEqual(try map("<p>ULTIMATE Octopus $50 per year</p><p>Account balance $1.00</p>").plan, "Ultimate Octopus")
    }

    /// Newlines and runs of spaces inside the markup collapse before the plan is read.
    func testWhitespaceAndLineBreaksAroundThePlanAreCollapsed() throws {
        let usage = try map("""
        <p>Total searches this period 42</p>
        <p>
          Starter
              $100
          per    year
        </p>
        """)
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(searchesCap(usage), 3600)
    }

    /// Billing-term words next to the name are not part of it.
    func testBillingTermWordsAreNotPartOfThePlanName() throws {
        for prefix in ["Yearly", "Annual", "Billed yearly", "Monthly"] {
            let usage = try map("<p>\(prefix) Professional $100 per year</p><p>Account balance $1.00</p>")
            XCTAssertEqual(usage.plan, "Professional", prefix)
        }
    }

    /// Every searches-unlimited plan on a yearly term reads as an Unlimited badge with no cap.
    func testYearlyUnlimitedPlansReadAsABadgeWithTheirOwnName() throws {
        let plans = [
            ("Professional $100 per year", "Professional"), ("Ultimate $200 per year", "Ultimate"),
            ("Family $200 per year", "Family"), ("Duo $140 per year", "Duo"),
            ("Team Ultimate $200 per year", "Team Ultimate")
        ]
        for (price, name) in plans {
            let usage = try map("<p>\(price)</p>")
            XCTAssertEqual(usage.plan, name, price)
            XCTAssertEqual(usage.lines, [.badge(label: "Searches", text: "Unlimited")], price)
        }
    }

    /// A yearly term's period runs from the last payment to the renewal, a year long.
    func testAYearlyTermCarriesAYearLongPeriod() throws {
        let usage = try map("""
        <p>Starter $100 per year</p>
        <p>Total searches this period 42</p>
        <p>Last payment was <b>USD $100.00</b> on <b>2026-01-10</b></p>
        <p>Next renewal is <b>2027-01-10</b></p>
        """)
        let renewal = try XCTUnwrap(KagiUsageMapper.utcDate(from: "2027-01-10"))
        XCTAssertEqual(usage.lines, [
            .progress(label: "Searches", used: 42, limit: 3600, format: .count(suffix: "searches"),
                      resetsAt: renewal, periodDurationMs: 365 * 24 * 60 * 60 * 1000)
        ])
    }

    /// A last payment more than a year before the renewal is misread text, so no period is claimed.
    func testAPeriodLongerThanAYearIsDropped() throws {
        let usage = try map("""
        <p>Starter $100 per year</p>
        <p>Total searches this period 42</p>
        <p>Last payment was <b>USD $100.00</b> on <b>2024-01-10</b></p>
        <p>Next renewal is <b>2027-01-10</b></p>
        """)
        XCTAssertEqual(usage.lines.first, .progress(
            label: "Searches", used: 42, limit: 3600, format: .count(suffix: "searches"),
            resetsAt: try XCTUnwrap(KagiUsageMapper.utcDate(from: "2027-01-10")), periodDurationMs: nil))
    }

    /// With no price on the page, the plan comes from the heading alone and no cap is guessed:
    /// the term is unknown, so a Starter count reads as a value, never a 300 or 3,600 meter.
    func testAPlanHeadingWithNoPriceNamesThePlanButInventsNoStarterCap() throws {
        let usage = try map("<p>Current Plan Starter</p><p>Total searches this period 42</p>")
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(usage.lines, [
            .values(label: "Searches", values: [MetricValue(number: 42, kind: .count, label: "searches")])
        ])
    }

    /// No heading and no price: the plan stays nil rather than guessed, and the usage still maps.
    func testAMissingPlanStaysNil() throws {
        let usage = try map("<p>Total searches this period 42</p>")
        XCTAssertNil(usage.plan)
        XCTAssertEqual(usage.lines, [
            .values(label: "Searches", values: [MetricValue(number: 42, kind: .count, label: "searches")])
        ])
    }

    /// A page that prints a zero cap must read as a plain count, never a bar that divides by zero.
    func testAZeroCapReadsAsAPlainCountNotABar() throws {
        let usage = try map("""
        <p><span>Total searches this period</span><strong>3/0</strong></p>
        <p>Starter $10 (+tax) per month</p>
        """)
        XCTAssertNil(searchesCap(usage))
        XCTAssertTrue(usage.lines.contains { line in
            if case .values(KagiUsageMapper.searchesLabel, _, _) = line { return true }
            return false
        })
    }

    /// Impossible calendar parts are rejected instead of rolling into another date.
    func testUTCDateRejectsImpossibleParts() {
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-13-01"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-00-10"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-05-32"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "0000-01-01"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: ""))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-02-31"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-04-31"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2026-02-29"))
        XCTAssertNil(KagiUsageMapper.utcDate(from: "2100-02-29"))
        XCTAssertEqual(
            KagiUsageMapper.utcDate(from: "2026-09-19"),
            CairnISO8601.date(from: "2026-09-19T00:00:00Z")
        )
        XCTAssertEqual(KagiUsageMapper.utcDate(from: "2026-9-19"), KagiUsageMapper.utcDate(from: "2026-09-19"))
        XCTAssertEqual(
            KagiUsageMapper.utcDate(from: "2024-02-29"),
            CairnISO8601.date(from: "2024-02-29T00:00:00Z")
        )
        XCTAssertEqual(
            KagiUsageMapper.utcDate(from: "2000-02-29"),
            CairnISO8601.date(from: "2000-02-29T00:00:00Z")
        )
    }

    /// February 31 on the billing page must not become a March renewal with a made-up period.
    func testAnImpossibleRenewalDateDoesNotRollForward() throws {
        let usage = try map("""
        <p>Total searches this period 12/300</p>
        <p>Starter $10 per month</p>
        <p>Last payment was 2026-01-31</p>
        <p>Next renewal is 2026-02-31</p>
        """)
        guard case .progress(KagiUsageMapper.searchesLabel, _, _, _, let resetsAt, let period) = usage.lines.first else {
            return XCTFail("expected a searches meter")
        }
        XCTAssertNil(resetsAt)
        XCTAssertNil(period)
    }
}
