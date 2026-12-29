import XCTest
@testable import Cairn

@MainActor
final class CursorSafetyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    nonisolated private static let accessToken = "e30." + Data(#"{"sub":"auth0|user_fake"}"#.utf8).base64EncodedString()
        .replacingOccurrences(of: "=", with: "") + ".sig"

    func testCursorHistorySourceHasTwentyMinuteRereadInterval() {
        let source = CursorHistorySource(client: CursorUsageClient(), accessToken: "token", accountID: "account-1")
        XCTAssertEqual(source.rereadInterval, 20 * 60)
    }

    func testCursorSecondaryReadsStripeCreditsAndGrokBotHourly() async throws {
        let account = Account(kind: .cursor, label: "Cursor")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: Self.accessToken, refreshToken: "refresh")), for: account.id)

        let clock = TestClock(start)
        let http = RoutingHTTPClient { request in
            switch request.url.path {
            case CursorUsageClient.usageURL.path:
                return .json(#"{"planUsage":{"totalPercentUsed":25},"enabled":true}"#)
            case CursorUsageClient.planURL.path:
                return .json(#"{"planInfo":{"planName":"Pro"}}"#)
            case CursorUsageClient.creditsURL.path:
                return .json(#"{"hasCreditGrants":true,"totalCents":10000,"usedCents":4000}"#)
            case CursorUsageClient.stripeURL.path:
                return .json(#"{"customerBalance":-2500,"membershipType":"pro"}"#)
            case CursorUsageClient.grokBotUsageURL.path:
                return .json(#"{"billingBrand":"fake","currentPeriodStart":"2026-10-20T00:00:00Z","hasAvailableUsage":true,"usagePercent":30}"#)
            case CursorUsageClient.usageSummaryURL.path:
                return .json(#"{"billingCycleStart":"2026-10-01T00:00:00Z","billingCycleEnd":"2026-11-01T00:00:00Z","membershipType":"pro"}"#)
            default:
                return HTTPResponse(statusCode: 404, headers: [:], body: Data())
            }
        }

        let runtime = AccountProviderRuntime(account: account, vault: vault, http: http, now: { clock.now })

        // Pass 1: initial read should read stripe, credits, and grok bot
        let first = try await runtime.refresh().get()
        func count(for path: String) -> Int {
            http.requests.count { $0.url.path == path }
        }
        XCTAssertEqual(count(for: CursorUsageClient.stripeURL.path), 1)
        XCTAssertEqual(count(for: CursorUsageClient.creditsURL.path), 1)
        XCTAssertEqual(count(for: CursorUsageClient.grokBotUsageURL.path), 1)

        // Pass 2 (15 min later): within the hour, should NOT read stripe, credits, or grok bot again
        clock.set(start.addingTimeInterval(15 * 60))
        let second = try await runtime.refresh().get()
        XCTAssertEqual(second.lines.map(\.label), first.lines.map(\.label), "the hourly values keep showing between their reads")
        XCTAssertEqual(count(for: CursorUsageClient.stripeURL.path), 1)
        XCTAssertEqual(count(for: CursorUsageClient.creditsURL.path), 1)
        XCTAssertEqual(count(for: CursorUsageClient.grokBotUsageURL.path), 1)

        // Pass 3 (after 1 hour): secondary reads are due again
        clock.set(start.addingTimeInterval(RefreshSetting.secondaryReadInterval))
        _ = await runtime.refresh()
        XCTAssertEqual(count(for: CursorUsageClient.stripeURL.path), 2)
        XCTAssertEqual(count(for: CursorUsageClient.creditsURL.path), 2)
        XCTAssertEqual(count(for: CursorUsageClient.grokBotUsageURL.path), 2)

        // forgetHourlyReads also resets them
        runtime.forgetHourlyReads()
        _ = await runtime.refresh()
        XCTAssertEqual(count(for: CursorUsageClient.stripeURL.path), 3)
        XCTAssertEqual(count(for: CursorUsageClient.creditsURL.path), 3)
        XCTAssertEqual(count(for: CursorUsageClient.grokBotUsageURL.path), 3)
    }
}
