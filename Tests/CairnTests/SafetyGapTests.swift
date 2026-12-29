import XCTest
@testable import Cairn

/// The limits the account-safety work set, pinned where the other suites only reach them through a
/// whole refresh: the constants, which failures count as a refused sign-in, and how many requests a
/// failed Antigravity or Devin read sends.
@MainActor
final class SafetyGapTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Intervals, jitter, and the manual floor

    func testTheManualFloorIsAMinuteAndTheJitterIsEightSeconds() {
        XCTAssertEqual(RefreshSetting.manualRefreshFloor, 60)
        XCTAssertEqual(RefreshSetting.accountJitter, 8)
    }

    func testNoProviderReadsMoreOftenThanEveryFiveMinutes() {
        for kind in ProviderKind.allCases {
            XCTAssertGreaterThanOrEqual(RefreshSetting.interval(for: kind), 5 * 60, kind.rawValue)
        }
        XCTAssertEqual(RefreshSetting.interval(for: .claude), 10 * 60)
        XCTAssertEqual(RefreshSetting.interval(for: .antigravity), 20 * 60)
    }

    func testAScheduledPassWithNoJitterNeverAsksForADelay() async {
        let asked = TestSwitch(0)
        let runtime = makeRuntime(id: "account")
        let store = WidgetDataStore(
            registry: .from([runtime]),
            providers: [runtime],
            cache: ProviderSnapshotCache(userDefaults: isolatedDefaults(), storageKey: "snapshots"),
            defaults: isolatedDefaults(),
            maxJitter: 0,
            jitter: { _ in
                asked.value += 1
                return 0
            }
        )

        await store.refresh(providerIDs: [runtime.provider.id], force: false)

        XCTAssertEqual(asked.value, 0)
        XCTAssertEqual(runtime.refreshCount, 1)
    }

    func testTheManualMinuteIsKeptPerAccount() async {
        let clock = TestClock(start)
        let first = makeRuntime(id: "first")
        let second = makeRuntime(id: "second")
        let store = WidgetDataStore.forTesting(
            [first, second], defaults: isolatedDefaults(), now: { clock.now }, manualRefreshFloor: 60
        )

        _ = await store.refresh(providerIDs: [first.provider.id], force: true)
        clock.set(start.addingTimeInterval(5))
        let outcomes = await store.refresh(providerIDs: [first.provider.id, second.provider.id], force: true)

        XCTAssertEqual(outcomes, [.cacheHit, .refreshed])
        XCTAssertEqual(first.refreshCount, 1)
        XCTAssertEqual(second.refreshCount, 1)
    }

    // MARK: A refused sign-in is not asked again

    func testOnlyAUnauthorizedOrForbiddenAnswerCountsAsARefusedSignIn() {
        let refused: [Error] = [
            ProviderError.requestFailed(401), ProviderError.requestFailed(403), ProviderError.signInExpired(.claude),
            ProviderError.signInRequired("Sign in again"), ProviderError.keyRejected("Rejected")
        ]
        for error in refused {
            XCTAssertTrue(RefreshFailure(error: error).refusedSignIn, "\(error)")
        }
        let other: [Error] = [
            ProviderError.requestFailed(500), ProviderError.requestFailed(404), ProviderError.rateLimited(retryAfter: 30),
            ProviderError.invalidResponse, URLError(.timedOut), URLError(.notConnectedToInternet)
        ]
        for error in other {
            XCTAssertFalse(RefreshFailure(error: error).refusedSignIn, "\(error)")
        }
    }

    func testAForcedRefreshIsHeldOnlyWhenItIsManualAndTheLastAnswerRefusedTheSignIn() {
        let retryAt = start.addingTimeInterval(600)
        func backoff(providerAsked: Bool = false, refusedSignIn: Bool) -> RefreshBackoff {
            RefreshBackoff(failures: 1, retryAt: retryAt, providerAsked: providerAsked, message: "x", refusedSignIn: refusedSignIn)
        }

        XCTAssertTrue(backoff(refusedSignIn: true).holds(at: start, forced: true, manual: true), "a 401 or 403 is not asked again")
        XCTAssertFalse(backoff(refusedSignIn: true).holds(at: start, forced: true), "a refresh Cairn starts itself runs")
        XCTAssertFalse(backoff(refusedSignIn: false).holds(at: start, forced: true, manual: true), "a 5xx or timeout may be retried")
        XCTAssertTrue(backoff(providerAsked: true, refusedSignIn: false).holds(at: start, forced: true, manual: true), "Retry-After always holds")
        XCTAssertTrue(backoff(refusedSignIn: false).holds(at: start, forced: false), "a scheduled pass waits")
        XCTAssertFalse(backoff(refusedSignIn: true).holds(at: retryAt, forced: true, manual: true), "the wait is over")
    }

    func testARefusedAnswerSetsTheFlagOnItsBackoffAndAServerErrorDoesNot() {
        let unauthorized = RefreshBackoff.after(RefreshFailure(error: ProviderError.requestFailed(403)), previous: nil, now: start)
        let serverError = RefreshBackoff.after(RefreshFailure(error: ProviderError.requestFailed(500)), previous: nil, now: start)

        XCTAssertTrue(unauthorized.refusedSignIn)
        XCTAssertFalse(serverError.refusedSignIn)
    }

    // MARK: Antigravity sends each read once

    func testARefusedOrRateLimitedAntigravityReadIsNotRetried() async {
        for status in [401, 403, 429, 500] {
            let http = RoutingHTTPClient { _ in .json("{}", status: status) }
            let client = AntigravityUsageClient(http: http)

            _ = try? await client.quotaSummary(token: "token", project: "proj-1")
            XCTAssertEqual(http.requests.count, 1, "a \(status) summary read was sent again")

            _ = try? await client.loadCodeAssist(token: "token")
            XCTAssertEqual(http.requests.count, 2, "a \(status) plan read was sent again")
            XCTAssertEqual(Set(http.requests.compactMap { $0.url.host() }), ["cloudcode-pa.googleapis.com"], "\(status)")
        }
    }

    // MARK: Devin's server allowlist

    func testDevinOnlyTrustsTheAllowlistedHostItself() {
        let trusted = ["https://server.codeium.com", "https://CODEIUM.com", "https://a.b.windsurf.com/path?x=1", "https://devin.ai:443"]
        for string in trusted {
            XCTAssertTrue(DevinLogin.isAllowedServerURL(URL(string: string)!), string)
        }
        let untrusted = [
            "https://evil.com/codeium.com", "https://codeium.com.evil.com", "https://evilcodeium.com", "https://user@evil.com",
            "https://evil.com#.codeium.com", "ftp://codeium.com", "https://127.0.0.1", "file:///etc/hosts"
        ]
        for string in untrusted {
            XCTAssertFalse(DevinLogin.isAllowedServerURL(URL(string: string)!), string)
        }
    }

    // MARK: Helpers

    private func makeRuntime(id: String) -> StubRuntime {
        let provider = Provider(id: id, kind: .openrouter)
        let descriptor = WidgetDescriptor(
            provider: provider, key: "usage", metricLabel: "Usage",
            sample: WidgetData(title: "Usage", kind: .percent, used: 10, limit: 100)
        )
        return StubRuntime(provider: provider, descriptors: [descriptor]) { _ in
            .success(ProviderSnapshot(
                provider: provider, plan: nil, lines: [.progress(label: "Usage", used: 10, limit: 100, format: .percent)],
                refreshedAt: Date()
            ))
        }
    }
}
