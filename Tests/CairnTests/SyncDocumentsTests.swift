import XCTest
@testable import Cairn

@MainActor
final class SyncDocumentsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func encoded<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func makeContainer(labels: [String], weeklyUsed: [Double]) -> (AppContainer, [String]) {
        let defaults = isolatedDefaults()
        let store = AccountStore(defaults: defaults, vault: InMemoryCredentialVault())
        let ids = labels.map { store.add(kind: .claude, label: $0, credential: .apiKey("sk-secret-\($0)")).cardID }
        let container = AppContainer.forTesting(accounts: store, defaults: defaults)
        for (id, used) in zip(ids, weeklyUsed) {
            container.dataStore.snapshots[id] = ProviderSnapshot(
                providerID: id, displayName: "Claude", plan: "Max",
                lines: [.progress(label: "Weekly", used: used, limit: 100, format: .percent,
                                  resetsAt: now.addingTimeInterval(3_600), periodDurationMs: 7 * 86_400_000)],
                refreshedAt: now
            )
        }
        return (container, ids)
    }

    func testTheSnapshotKeepsTheSavedOrderAndNeverCarriesACredential() throws {
        let (container, ids) = makeContainer(labels: ["Work", "Personal"], weeklyUsed: [20, 40])
        let document = SyncDocumentBuilder.snapshot(
            dataStore: container.dataStore, layout: container.layout, deviceID: "mac-1", deviceName: "Studio", now: now
        )

        XCTAssertEqual(document.schema, "cairn.snapshot.v1")
        XCTAssertEqual(document.families.map(\.kind), ["claude"])
        XCTAssertEqual(document.families[0].accounts.map(\.id), ids)
        XCTAssertEqual(document.families[0].accounts.map(\.label), ["Work", "Personal"])
        XCTAssertEqual(document.families[0].accounts[0].plan, "Max")
        let json = try encoded(document)
        XCTAssertFalse(json.contains("sk-secret"))
    }

    func testALimitCarriesBothReadingsAndWhatThePhoneNeedsForPaceAndResets() throws {
        let (container, _) = makeContainer(labels: ["Work"], weeklyUsed: [100])
        let document = SyncDocumentBuilder.snapshot(
            dataStore: container.dataStore, layout: container.layout, deviceID: "mac-1", deviceName: "Studio", now: now
        )
        let weekly = try XCTUnwrap(document.families.first?.accounts.first?.lines.first { $0.title.contains("Weekly") })

        XCTAssertEqual(weekly.usedText, "100%")
        XCTAssertEqual(weekly.leftText, "0%")
        XCTAssertEqual(weekly.limit, 100)
        XCTAssertEqual(weekly.resetsAt, now.addingTimeInterval(3_600))
        XCTAssertEqual(weekly.periodDurationMs, 7 * 86_400_000)
        XCTAssertNil(weekly.figures)
    }

    func testDailyUsageIsKeyedByTheProvidersOwnDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9))!
        var history = UsageHistory(calendar: calendar, asOf: day.addingTimeInterval(3_600))
        history.days[day] = UsageDay(totals: UsageTotals(values: [.spend: 1.25, .tokens: 4_000]))

        let daily = try XCTUnwrap(DailyUsage(history))

        XCTAssertEqual(daily.timeZone, "America/New_York")
        XCTAssertEqual(daily.days["2026-11-09"]?[.spend], 1.25)
        XCTAssertEqual(daily.days["2026-11-09"]?[.tokens], 4_000)
    }

    func testTheHistoryListsOnlyAccountsWithReadDays() throws {
        let (container, ids) = makeContainer(labels: ["Work", "Personal"], weeklyUsed: [20, 40])
        container.dataStore.snapshots[ids[1]]?.dailyUsage = DailyUsage(
            timeZone: "UTC", days: ["2026-11-09": UsageTotals(values: [.tokens: 12])]
        )

        let document = SyncDocumentBuilder.history(
            dataStore: container.dataStore, layout: container.layout, deviceID: "mac-1", deviceName: "Studio", now: now
        )

        XCTAssertEqual(document.schema, "cairn.history.v1")
        XCTAssertEqual(document.accounts.map(\.id), [ids[1]])
        XCTAssertTrue(try encoded(document).contains("\"tokens\":12"))
    }
}
