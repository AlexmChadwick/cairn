import XCTest
@testable import Cairn

/// A manual refresh (⌘R, or an account's Refresh) can't hammer a provider: one request a minute per
/// account, clicks during a read join it, and a refused sign-in keeps its wait.
@MainActor
final class RefreshCadenceSafetyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testAManualRefreshSendsAtMostOneRequestAMinutePerAccount() async {
        let clock = TestClock(start)
        let runtime = makeRuntime(clock: clock)
        let store = WidgetDataStore.forTesting([runtime], defaults: isolatedDefaults(), now: { clock.now }, manualRefreshFloor: 60)

        let first = await store.refresh(providerIDs: [runtime.provider.id], force: true)
        clock.set(start.addingTimeInterval(10))
        let second = await store.refresh(providerIDs: [runtime.provider.id], force: true)
        XCTAssertEqual(first, [.refreshed])
        XCTAssertEqual(second, [.cacheHit])
        XCTAssertEqual(runtime.refreshCount, 1, "a second click within a minute sent another request")

        clock.set(start.addingTimeInterval(60))
        let third = await store.refresh(providerIDs: [runtime.provider.id], force: true)
        XCTAssertEqual(third, [.refreshed])
        XCTAssertEqual(runtime.refreshCount, 2)
    }

    func testTheMinuteCountsFromAScheduledRequestToo() async {
        let clock = TestClock(start)
        let runtime = makeRuntime(clock: clock)
        let store = WidgetDataStore.forTesting([runtime], defaults: isolatedDefaults(), now: { clock.now }, manualRefreshFloor: 60)

        await store.refreshAll()
        clock.set(start.addingTimeInterval(30))
        await store.refreshAll(force: true)

        XCTAssertEqual(runtime.refreshCount, 1)
    }

    func testARefreshCairnStartsItselfIsNotHeldByTheManualMinute() async {
        let clock = TestClock(start)
        let runtime = makeRuntime(clock: clock)
        let store = WidgetDataStore.forTesting([runtime], defaults: isolatedDefaults(), now: { clock.now }, manualRefreshFloor: 60)

        await store.refreshAll(force: true)
        clock.set(start.addingTimeInterval(5))
        let afterClaim = await store.refresh(providerID: runtime.provider.id, force: true)

        XCTAssertEqual(afterClaim, .refreshed, "the refresh after a claim or a mode change must read the new values")
        XCTAssertEqual(runtime.refreshCount, 2)
    }

    func testManualClicksDuringAReadJoinItInsteadOfSendingAnother() async throws {
        let account = Account(kind: .openrouter, label: "Work")
        let vault = InMemoryCredentialVault()
        try vault.save(.apiKey("key"), for: account.id)
        let read = HeldResponse()
        let http = RoutingHTTPClient { _ in
            await read.hold()
            return HTTPResponse(statusCode: 401, headers: [:], body: Data())
        }
        let runtime = AccountProviderRuntime(account: account, vault: vault, http: http)
        let store = WidgetDataStore.forTesting([runtime], defaults: isolatedDefaults())
        let id = runtime.provider.id

        let first = Task { await store.refresh(providerID: id) }
        await read.waitUntilHeld()
        let clicks = (0..<3).map { _ in Task { await store.refresh(providerID: id, force: true, manual: true) } }
        try await Task.sleep(for: .milliseconds(50))
        await read.release()
        _ = await first.value
        for click in clicks { _ = await click.value }

        XCTAssertEqual(http.requests.count, 1, "each click sent its own request after the one in flight")
    }

    func testAManualRefreshWaitsOutARefusedSignInButNotAnOfflineFailure() async {
        let clock = TestClock(start)
        let refused = makeRuntime([.failure(RefreshFailure(error: ProviderError.signInExpired(.claude)))])
        let offline = makeRuntime([.failure(RefreshFailure(error: URLError(.notConnectedToInternet)))], id: "offline")
        let store = WidgetDataStore.forTesting([refused, offline], defaults: isolatedDefaults(), now: { clock.now })

        await store.refreshAll()
        clock.set(start.addingTimeInterval(1))
        await store.refreshAll(force: true)

        XCTAssertEqual(refused.refreshCount, 1, "⌘R asked again right after the provider refused the sign-in")
        XCTAssertEqual(offline.refreshCount, 2, "⌘R must retry at once when the provider was never reached")

        let afterClaim = await store.refresh(providerID: refused.provider.id, force: true)
        XCTAssertEqual(afterClaim, .failed, "a refresh Cairn starts after a claim still runs past the wait")
        XCTAssertEqual(refused.refreshCount, 2)
    }

    func testAScheduledPassDelaysEachAccountAndAManualOneDoesNot() async {
        let delays = TestSwitch(0)
        let runtime = makeRuntime()
        let store = WidgetDataStore(
            registry: .from([runtime]),
            providers: [runtime],
            cache: ProviderSnapshotCache(userDefaults: isolatedDefaults(), storageKey: "snapshots"),
            defaults: isolatedDefaults(),
            manualRefreshFloor: 0,
            jitter: { range in
                XCTAssertEqual(range, 0..<RefreshSetting.accountJitter)
                delays.value += 1
                return 0
            }
        )

        await store.refresh(providerIDs: [runtime.provider.id], force: false)
        XCTAssertEqual(delays.value, 1)
        await store.refresh(providerIDs: [runtime.provider.id], force: true)
        XCTAssertEqual(delays.value, 1, "a manual refresh waited for a random delay")
        XCTAssertEqual(runtime.refreshCount, 2)
    }

    func testProvidersRefreshOnTheirOwnIntervals() {
        let expected: [(ProviderKind, TimeInterval)] = [
            (.claude, 10 * 60), (.cursor, 15 * 60), (.copilot, 15 * 60), (.muse, 15 * 60), (.antigravity, 20 * 60), (.kagi, 60 * 60),
            (.codex, 5 * 60), (.devin, 5 * 60), (.grok, 5 * 60), (.kiro, 5 * 60), (.ollama, 5 * 60), (.opencodeGo, 5 * 60),
            (.openrouter, 5 * 60), (.zai, 5 * 60), (.mistral, 5 * 60)
        ]
        XCTAssertEqual(expected.count, ProviderKind.allCases.count)
        for (kind, interval) in expected {
            XCTAssertEqual(RefreshSetting.interval(for: kind), interval, kind.rawValue)
            XCTAssertEqual(RefreshSetting.stalenessThreshold(for: kind), interval * 2, kind.rawValue)
        }
    }

    func testAScheduledPassReadsAnAccountOnlyOnceItsIntervalIsUp() async {
        let clock = TestClock(start)
        let kagi = makeRuntime(kind: .kagi, clock: clock)
        let store = WidgetDataStore.forTesting([kagi], defaults: isolatedDefaults(), now: { clock.now })

        for minutes in stride(from: 0, to: 60, by: 5) {
            clock.set(start.addingTimeInterval(TimeInterval(minutes) * 60))
            await store.refreshAll()
        }
        XCTAssertEqual(kagi.refreshCount, 1, "Kagi's billing page is read once an hour")
        XCTAssertNil(store.stalenessHint(for: kagi.provider.id), "a 55-minute-old Kagi read is not stale")

        clock.set(start.addingTimeInterval(60 * 60))
        await store.refreshAll()
        XCTAssertEqual(kagi.refreshCount, 2)
    }

    private func makeRuntime(
        _ results: [Result<ProviderSnapshot, RefreshFailure>]? = nil,
        kind: ProviderKind = .openrouter,
        id: String = "account",
        clock: TestClock? = nil
    ) -> StubRuntime {
        let provider = Provider(id: id, kind: kind)
        let descriptor = WidgetDescriptor(
            provider: provider, key: "usage", metricLabel: "Usage",
            sample: WidgetData(title: "Usage", kind: .percent, used: 10, limit: 100)
        )
        return StubRuntime(provider: provider, descriptors: [descriptor]) { count in
            if let results { return results[min(count, results.count - 1)] }
            return .success(ProviderSnapshot(
                provider: provider, plan: nil, lines: [.progress(label: "Usage", used: 10, limit: 100, format: .percent)],
                refreshedAt: clock?.now ?? Date()
            ))
        }
    }
}
