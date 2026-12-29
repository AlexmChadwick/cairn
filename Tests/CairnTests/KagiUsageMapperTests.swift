import XCTest
@testable import Cairn

/// Markup as the research note's community sources documented Kagi's billing page: Microck/kagi-cli
/// (the 22 August 2026 AI usage box, the Norwegian Starter boxes) and the GNOME extension (the older
/// combined Total AI cost text, the last payment line). No live page was fetched.
enum KagiFixtures {
    static let starterNorwegianHTML = #"""
    <html><body>
    <div class="billing_box">
      <div class="billing_box_body">
        <div class="billing_box_count_box">
          <div class="billing_box_count_title">Søk</div>
          <div class="billing_box_count_num">3/300</div>
        </div>
        <div class="billing_box_count_box">
          <div class="billing_box_count_title">Assistant-interaksjoner</div>
          <div class="billing_box_count_num"><span>8</span>/300</div>
        </div>
        <div class="billing_box_count_box">
          <div class="billing_box_count_title">Orion Browser</div>
          <div class="billing_box_count_num">4/20</div>
        </div>
      </div>
    </div>
    <p>Starter $10 (+tax) per month</p>
    <p>Saldo: $4,99</p>
    <p>Neste fornyelse er <b>2026-09-19</b></p>
    </body></html>
    """#

    static let starterEnglishHTML = #"""
    <html><body>
    <p><span>Total searches this period</span><strong>3/300</strong></p>
    <p><span>Assistant interactions this period</span><strong><span>8</span>/300</strong></p>
    <p>Switch Plan Starter $10 (+tax) per month</p>
    <p>Account balance $4.99</p>
    <p>Last payment was <b>USD $10.00</b> on <b>2026-08-19</b></p>
    <p>Next renewal is <b>2026-09-19</b></p>
    </body></html>
    """#

    static let trialHTML = #"""
    <html><body>
    <div class="billing_box_count_box">
      <div class="billing_box_count_title">Trial searches used</div>
      <div class="billing_box_count_num">42</div>
    </div>
    <div class="billing_box_count_box">
      <div class="billing_box_count_title">Trial Assistant interactions used</div>
      <div class="billing_box_count_num">17</div>
    </div>
    </body></html>
    """#

    static let ultimateHTML = #"""
    <html><body>
    <div class="billing_box_count_box">
      <div class="billing_box_count_title">AI usage (USD)</div>
      <div class="billing_box_count_num"><span>$12.76</span>/20.00</div>
    </div>
    <p>Ultimate Octopus $50 (+tax) per month</p>
    <p>Next renewal is <b>2026-09-22</b></p>
    </body></html>
    """#

    static let professionalHTML = #"""
    <html><body>
    <p><span>Total AI cost this period (USD)</span><strong>$0,00/25,00</strong></p>
    <p>Professional $25 (+tax) per month</p>
    <p>Last payment was <b>USD $25.00</b> on <b>2026-08-19</b></p>
    <p>Next renewal is <b>2026-09-19</b></p>
    <h3>December 2025</h3>
    <table>
      <tr><th>Date (UTC)</th><th>Searches</th><th>AI Cost (USD)</th></tr>
      <tr><td>2025-12-01</td><td>1,234</td><td>$4.05</td></tr>
      <tr><td>2025-12-02</td><td>13</td><td>$0.75</td></tr>
    </table>
    </body></html>
    """#

    static let reorderedColumnsHTML = #"""
    <html><body>
    <table>
      <tr><th>AI Cost (USD)</th><th>Date</th><th>Searches</th></tr>
      <tr><td>$2.00</td><td>2025-12-03</td><td>7</td></tr>
      <tr><td>$3.00</td><td>2025-12-04</td><td>5</td></tr>
    </table>
    <p>Professional $25 (+tax) per month</p>
    </body></html>
    """#

    static let starterNoCapHTML = #"""
    <html><body>
    <p>Total searches this period <strong>42</strong></p>
    <p>Switch Plan Starter $10 (+tax) per month</p>
    <p>Next renewal is <b>2026-09-19</b></p>
    </body></html>
    """#

    static let starterYearlyNoCapHTML = #"""
    <html><body>
    <p>Total searches this period <strong>42</strong></p>
    <p>Starter $100 per year</p>
    </body></html>
    """#

    static let familyHTML = #"""
    <html><body>
    <p>Current Plan Family $20 (+tax) per month</p>
    <p>Total AI cost this period (USD) $4.50 / $20.00</p>
    <p>Next renewal is <b>2026-12-01</b></p>
    <footer>Welcome to Kagi</footer>
    </body></html>
    """#

    static let duoHTML = #"""
    <html><body>
    <p>Duo $14 (+tax) per month</p>
    <p>Account balance $3.00</p>
    </body></html>
    """#

    static let teamHTML = #"""
    <html><body>
    <p>Plan Type Team Ultimate</p>
    <p>Total AI cost this period (USD) <span>$2.00</span>/25.00</p>
    </body></html>
    """#

    static let trialNamedHTML = #"""
    <html><body>
    <p>Plan Type Trial</p>
    <div class="billing_box_count_title">Trial searches used</div>
    <div class="billing_box_count_num">40</div>
    <div class="billing_box_count_title">AI interactions</div>
    <div class="billing_box_count_num">7</div>
    <div class="billing_box_count_title">Trial Assistant interactions used</div>
    <div class="billing_box_count_num">9</div>
    </body></html>
    """#

    static let hyphenatedBoxesHTML = #"""
    <html><body>
    <script>var klass = "billing_box_count_title";</script>
    <div class="billing-box-count-title">Total searches this period</div>
    <div class="billing-box-count-num">3 / 300</div>
    <p>Starter $5 (+tax) per month</p>
    </body></html>
    """#

    static let searchesOfHTML = #"""
    <html><body>
    <p>Total searches this period 12 of 300</p>
    <p>Starter $5 per month</p>
    </body></html>
    """#

    static let unlimitedWordHTML = #"""
    <html><body>
    <div class="billing_box_count_title">Total searches this period</div>
    <div class="billing_box_count_num">Unlimited</div>
    <table>
      <tr><th>Date</th><th>Searches</th></tr>
      <tr><td>2026-11-01</td><td>4</td></tr>
    </table>
    <p>Ultimate $25 (+tax) per month</p>
    </body></html>
    """#

    static let yearlyNorwegianHTML = #"""
    <html><body>
    <p>Total searches this period 42</p>
    <p>Starter $100 per år</p>
    </body></html>
    """#

    static let accountLoginHTML = #"""
    <!doctype html>
    <html><head><title>
      Sign in or sign up to Kagi
    </title></head>
    <body>
    <h1>Sign in or sign up to Kagi</h1>
    <form method="POST" action="/loginname?/email&amp;requestId=sample">
      <input type="email" name="email">
    </form>
    </body></html>
    """#

    static let marketingLoggedOutHTML = #"""
    <html><head><title>Kagi Search - A Premium Search Engine</title></head>
    <body>Welcome to Kagi, the paid search engine that gives power back to the user</body></html>
    """#

    static let welcomeFooterOnlyHTML = #"""
    <html><body><footer>Welcome to Kagi</footer><p>Nothing else here.</p></body></html>
    """#

    /// A later Switch Plan price must not rename the current plan. The filler pushes that price
    /// past the heading's window.
    static let currentPlanBeforeSwitchHTML = #"""
    <html><body>
    <p>Current Plan Professional</p>
    <p>Total AI cost this period (USD) $1.00 / $25.00</p>
    <p>\#(String(repeating: "Other billing note. ", count: 20))</p>
    <p>Switch Plan Starter $5 (+tax) per month</p>
    </body></html>
    """#

    static let loggedOutHTML = #"""
    <html><body>
    <form action="/login" method="post">
      <input type="password" name="password">
      <button>Sign In</button>
    </form>
    <p>Welcome to Kagi!</p>
    </body></html>
    """#

    static let noDetailsHTML = #"<html><body><h1>Kagi</h1><p>Down for maintenance, back soon.</p></body></html>"#

    static let exhaustedStarterHTML = #"""
    <html><body>
    <div class="billing_box_count_box">
      <div class="billing_box_count_title">Søk</div>
      <div class="billing_box_count_num">300/300</div>
    </div>
    <div class="billing_box_count_box">
      <div class="billing_box_count_title">Assistant-interaksjoner</div>
      <div class="billing_box_count_num">300/300</div>
    </div>
    <p>Starter $10 (+tax) per month</p>
    <p>Next renewal is <b>2026-09-19</b></p>
    </body></html>
    """#
}

final class KagiUsageMapperTests: XCTestCase {
    private func renewal(_ iso: String) throws -> Date {
        try XCTUnwrap(KagiUsageMapper.utcDate(from: iso))
    }

    private func map(_ html: String) throws -> ProviderUsage {
        try KagiUsageMapper.mapBilling(html)
    }

    /// The localized Starter fixture the research note carries: the searches and Assistant boxes, a
    /// renewal date in Norwegian, and an Orion Browser block that must not count as usage.
    func testStarterBoxesParseWithLocalizedTitlesRenewalAndBalance() throws {
        let usage = try map(KagiFixtures.starterNorwegianHTML)

        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(usage.lines, [
            .progress(label: "Searches", used: 3, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: nil),
            .progress(label: "Assistant", used: 8, limit: 300, format: .count(suffix: "interactions"),
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: nil),
            .values(label: "Account Balance", values: [MetricValue(number: 4.99, kind: .dollars)])
        ])
    }

    /// The official English wording, written inline instead of in billing boxes, plus the last
    /// payment line that names the period's length.
    func testEnglishStarterInlineFiguresCarryThePeriodFromLastPaymentToRenewal() throws {
        let usage = try map(KagiFixtures.starterEnglishHTML)

        XCTAssertEqual(usage.plan, "Starter")
        let periodMs = 31 * 24 * 60 * 60 * 1000
        XCTAssertEqual(usage.lines, [
            .progress(label: "Searches", used: 3, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: periodMs),
            .progress(label: "Assistant", used: 8, limit: 300, format: .count(suffix: "interactions"),
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: periodMs),
            .values(label: "Account Balance", values: [MetricValue(number: 4.99, kind: .dollars)])
        ])
    }

    /// Trial counts without caps read as values: the trial's AI cap is documented inconsistently by
    /// Kagi itself (100 on one page, 50 on another), so none is invented.
    func testTrialCountsWithoutCapsReadAsValuesAndInventNoCap() throws {
        let usage = try map(KagiFixtures.trialHTML)

        XCTAssertNil(usage.plan)
        XCTAssertEqual(usage.lines, [
            .values(label: "Searches", values: [MetricValue(number: 42, kind: .count, label: "searches")]),
            .values(label: "Assistant", values: [MetricValue(number: 17, kind: .count, label: "interactions")])
        ])
    }

    /// The 22 August 2026 Ultimate layout: the AI usage box's used and limit live in separate
    /// children, and a plan with unlimited searches reads as a badge rather than an invented cap.
    func testTheCurrentAIUsageBoxParsesAndUnlimitedSearchesReadAsABadge() throws {
        let usage = try map(KagiFixtures.ultimateHTML)

        XCTAssertEqual(usage.plan, "Ultimate Octopus")
        XCTAssertEqual(usage.lines, [
            .badge(label: "Searches", text: "Unlimited"),
            .progress(label: "AI Usage", used: 12.76, limit: 20, format: .dollars,
                      resetsAt: try renewal("2026-09-22"), periodDurationMs: nil)
        ])
    }

    /// The older combined AI cost text with decimal commas, next to the daily table: the table's
    /// calendar-month searches are a value, never a period meter, since Kagi's CLI notes the table
    /// may not match the billing period.
    func testTheOlderTotalAICostTextAndTheDailyTableParse() throws {
        let usage = try map(KagiFixtures.professionalHTML)

        XCTAssertEqual(usage.plan, "Professional")
        let periodMs = 31 * 24 * 60 * 60 * 1000
        XCTAssertEqual(usage.lines, [
            .values(label: "Searches", values: [MetricValue(number: 1247, kind: .count, label: "searches")]),
            .progress(label: "AI Usage", used: 0, limit: 25, format: .dollars,
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: periodMs)
        ])
    }

    /// The daily table's columns are chosen by their header names, never by position, and grouped
    /// thousands ("1,234") are summed as whole figures.
    func testDailyColumnsAreSelectedByHeaderNameNotPosition() throws {
        let searches = try map(KagiFixtures.reorderedColumnsHTML)

        XCTAssertEqual(searches.lines, [
            .values(label: "Searches", values: [MetricValue(number: 12, kind: .count, label: "searches")])
        ])
    }

    /// A page with a count but no cap, on a plan whose name is unambiguous, falls back to the cap
    /// Kagi documents for it: Starter 300 a month, 3,600 for the year.
    func testAStarterCountWithNoCapFallsBackToTheDocumentedCap() throws {
        let monthly = try map(KagiFixtures.starterNoCapHTML)
        XCTAssertEqual(monthly.lines, [
            .progress(label: "Searches", used: 42, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: try renewal("2026-09-19"), periodDurationMs: nil)
        ])

        let yearly = try map(KagiFixtures.starterYearlyNoCapHTML)
        XCTAssertEqual(yearly.lines, [
            .progress(label: "Searches", used: 42, limit: 3600, format: .count(suffix: "searches"),
                      resetsAt: nil, periodDurationMs: nil)
        ])
    }

    /// The signed-out page: the HTTP client follows Kagi's redirect, so the page itself carries
    /// the marker, and the session link is reported as rejected, never as an invalid response.
    func testALoggedOutPageIsARejectedSessionLink() {
        XCTAssertThrowsError(try map(KagiFixtures.loggedOutHTML)) { error in
            XCTAssertEqual(
                error as? ProviderError, .keyRejected(KagiUsageMapper.signedOutMessage),
                "the logged-out page must reject the session link, not report an invalid response"
            )
        }
    }

    /// A page with no billing details the parser recognizes and no sign-in form is an invalid
    /// response, so an outage is never mistaken for an expired session.
    func testAPageWithNoRecognizedDetailsIsAnInvalidResponse() {
        XCTAssertThrowsError(try map(KagiFixtures.noDetailsHTML)) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }

    func testExhaustedStarterCapsReadAtOneHundredPercentUsed() throws {
        let usage = try map(KagiFixtures.exhaustedStarterHTML)
        XCTAssertEqual(usage.plan, "Starter")
        let renewal = try renewal("2026-09-19")
        guard case .progress(KagiUsageMapper.searchesLabel, let searches, 300, _, let searchReset, _)? =
            usage.lines.first(where: { $0.label == KagiUsageMapper.searchesLabel })
        else { return XCTFail("expected Searches") }
        XCTAssertEqual(searches, 300)
        XCTAssertEqual(searchReset, renewal)
        guard case .progress(KagiUsageMapper.assistantLabel, let assistant, 300, _, let assistantReset, _)? =
            usage.lines.first(where: { $0.label == KagiUsageMapper.assistantLabel })
        else { return XCTFail("expected Assistant") }
        XCTAssertEqual(assistant, 300)
        XCTAssertEqual(assistantReset, renewal)
    }

    /// Family, Duo, and Team include unlimited searches. The bar is a badge, not an invented cap.
    /// A spaced AI-cost figure keeps its pool. The signed-in footer's "Welcome to Kagi" is ignored.
    func testFamilyDuoAndTeamSearchesAreUnlimited() throws {
        let family = try map(KagiFixtures.familyHTML)
        XCTAssertEqual(family.plan, "Family")
        XCTAssertEqual(family.lines, [
            .badge(label: "Searches", text: "Unlimited"),
            .progress(label: "AI Usage", used: 4.50, limit: 20, format: .dollars,
                      resetsAt: try renewal("2026-12-01"), periodDurationMs: nil)
        ])

        let duo = try map(KagiFixtures.duoHTML)
        XCTAssertEqual(duo.plan, "Duo")
        XCTAssertEqual(duo.lines, [
            .badge(label: "Searches", text: "Unlimited"),
            .values(label: "Account Balance", values: [MetricValue(number: 3, kind: .dollars)])
        ])

        let team = try map(KagiFixtures.teamHTML)
        XCTAssertEqual(team.plan, "Team Ultimate")
        XCTAssertEqual(team.lines, [
            .badge(label: "Searches", text: "Unlimited"),
            .progress(label: "AI Usage", used: 2, limit: 25, format: .dollars, resetsAt: nil, periodDurationMs: nil)
        ])

        let kept = try map(KagiFixtures.currentPlanBeforeSwitchHTML)
        XCTAssertEqual(kept.plan, "Professional")
        XCTAssertEqual(kept.lines, [
            .badge(label: "Searches", text: "Unlimited"),
            .progress(label: "AI Usage", used: 1, limit: 25, format: .dollars, resetsAt: nil, periodDurationMs: nil)
        ])
    }

    /// Trial searches fall back to the documented 100. Assistant does not: Kagi's FAQ says 50 AI-tool
    /// interactions and the plan page says 100, so a count with no cap stays a value. When both
    /// boxes are present, the Assistant box wins over the generic AI-interactions box.
    func testANamedTrialUsesTheSearchCapAndNotAnAssistantCap() throws {
        let usage = try map(KagiFixtures.trialNamedHTML)
        XCTAssertEqual(usage.plan, "Trial")
        XCTAssertEqual(usage.lines, [
            .progress(label: "Searches", used: 40, limit: 100, format: .count(suffix: "searches"),
                      resetsAt: nil, periodDurationMs: nil),
            .values(label: "Assistant", values: [MetricValue(number: 9, kind: .count, label: "interactions")])
        ])
    }

    /// Hyphenated classes, a class name copied into a script, a spaced slash, and "12 of 300".
    func testHyphenatedBoxesAndSpacedOrWordedFiguresParse() throws {
        let hyphenated = try map(KagiFixtures.hyphenatedBoxesHTML)
        XCTAssertEqual(hyphenated.plan, "Starter")
        XCTAssertEqual(hyphenated.lines, [
            .progress(label: "Searches", used: 3, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: nil, periodDurationMs: nil)
        ])

        let ofForm = try map(KagiFixtures.searchesOfHTML)
        XCTAssertEqual(ofForm.lines, [
            .progress(label: "Searches", used: 12, limit: 300, format: .count(suffix: "searches"),
                      resetsAt: nil, periodDurationMs: nil)
        ])
    }

    /// The word Unlimited is the period's reading, so the calendar-month table does not replace it.
    func testAnUnlimitedWordBeatsTheDailyTable() throws {
        let usage = try map(KagiFixtures.unlimitedWordHTML)
        XCTAssertEqual(usage.plan, "Ultimate")
        XCTAssertEqual(usage.lines, [
            .badge(label: "Searches", text: "Unlimited")
        ])
    }

    /// A yearly price written "per år" still selects the yearly Starter cap.
    func testANorwegianYearlyPriceUsesTheYearlySearchCap() throws {
        let usage = try map(KagiFixtures.yearlyNorwegianHTML)
        XCTAssertEqual(usage.plan, "Starter")
        XCTAssertEqual(usage.lines, [
            .progress(label: "Searches", used: 42, limit: 3600, format: .count(suffix: "searches"),
                      resetsAt: nil, periodDurationMs: nil)
        ])
    }

    /// The account host's login page, observed without a session, and the older marketing homepage.
    /// A footer that only says "Welcome to Kagi" is not an expired session.
    func testTheObservedSignInPageIsARejectedSessionLink() {
        for html in [KagiFixtures.accountLoginHTML, KagiFixtures.marketingLoggedOutHTML] {
            XCTAssertThrowsError(try map(html)) { error in
                XCTAssertEqual(error as? ProviderError, .keyRejected(KagiUsageMapper.signedOutMessage))
            }
        }
        XCTAssertThrowsError(try map(KagiFixtures.welcomeFooterOnlyHTML)) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }
}
