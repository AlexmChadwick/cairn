import XCTest
@testable import Cairn

final class ProviderSnapshotCacheTests: XCTestCase {
    private func snapshot(_ id: String, used: Double, now: Date) -> ProviderSnapshot {
        ProviderSnapshot(
            providerID: id,
            displayName: id.capitalized,
            lines: [.progress(label: "Session", used: used, limit: 100, format: .percent)],
            refreshedAt: now
        )
    }

    func testEverySaveReachesDisk() {
        let defaults = isolatedDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        ProviderSnapshotCache(userDefaults: defaults, storageKey: "k").save([
            "alpha": snapshot("alpha", used: 10, now: now),
            "beta": snapshot("beta", used: 20, now: now),
        ])

        let reloaded = ProviderSnapshotCache(userDefaults: defaults, storageKey: "k").load()
        XCTAssertEqual(reloaded["alpha"]?.lines.first, .progress(label: "Session", used: 10, limit: 100, format: .percent))
        XCTAssertEqual(reloaded["beta"]?.lines.first, .progress(label: "Session", used: 20, limit: 100, format: .percent))
        XCTAssertEqual(reloaded["alpha"]?.refreshedAt, now)
    }

    func testAnOlderLineOnlyHistorySnapshotStillLoads() throws {
        let defaults = isolatedDefaults()
        // Wire format before history details were saved alongside their displayed lines.
        let saved = #"""
        {"snapshots":{"codex@abc":{"providerID":"codex@abc","displayName":"ChatGPT","refreshedAt":"2026-10-31T08:00:00Z",
        "lines":[{"values":{"label":"Yesterday","values":[{"number":4200,"kind":"count","label":"tokens"}],"expiriesAt":[]}}]}}}
        """#
        defaults.set(Data(saved.utf8), forKey: "k")

        let snapshot = try XCTUnwrap(ProviderSnapshotCache(userDefaults: defaults, storageKey: "k").load()["codex@abc"])
        XCTAssertEqual(snapshot.line(label: "Yesterday"), .values(label: "Yesterday", values: [MetricValue(number: 4200, kind: .count, label: "tokens")]))
        XCTAssertNil(snapshot.usageBreakdowns)
    }

    func testNothingStoredLoadsAsEmpty() {
        XCTAssertTrue(ProviderSnapshotCache(userDefaults: isolatedDefaults(), storageKey: "k").load().isEmpty)
    }

    func testUnreadableStoredDataLoadsAsEmptyInsteadOfCrashing() {
        let defaults = isolatedDefaults()
        let cache = ProviderSnapshotCache(userDefaults: defaults, storageKey: "k")
        let corrupt = [
            "not json at all",
            #"{"snapshots":"#,
            #"{"snapshots":[]}"#,
            #"{"snapshots":{"a":{"providerID":"a"}}}"#,
            "",
        ]
        for text in corrupt {
            defaults.set(Data(text.utf8), forKey: "k")
            XCTAssertTrue(cache.load().isEmpty, "\(text.isEmpty ? "empty data" : text) should load as empty")
        }
    }

    func testASaveAfterCorruptionReplacesTheBadData() {
        let defaults = isolatedDefaults()
        defaults.set(Data("garbage".utf8), forKey: "k")
        let cache = ProviderSnapshotCache(userDefaults: defaults, storageKey: "k")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        cache.save(["alpha": snapshot("alpha", used: 5, now: now)])
        XCTAssertEqual(cache.load().keys.sorted(), ["alpha"])
    }

    func testSavingFewerSnapshotsDropsTheRemovedOnes() {
        let defaults = isolatedDefaults()
        let cache = ProviderSnapshotCache(userDefaults: defaults, storageKey: "k")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        cache.save(["alpha": snapshot("alpha", used: 1, now: now), "beta": snapshot("beta", used: 2, now: now)])
        cache.save(["beta": snapshot("beta", used: 3, now: now)])
        let reloaded = cache.load()
        XCTAssertEqual(reloaded.keys.sorted(), ["beta"])
        XCTAssertEqual(reloaded["beta"]?.lines.first, .progress(label: "Session", used: 3, limit: 100, format: .percent))
    }

    func testDifferentStorageKeysDoNotShareSnapshots() {
        let defaults = isolatedDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        ProviderSnapshotCache(userDefaults: defaults, storageKey: "one").save(["alpha": snapshot("alpha", used: 1, now: now)])
        XCTAssertTrue(ProviderSnapshotCache(userDefaults: defaults, storageKey: "two").load().isEmpty)
    }

    func testOneUnreadableEntryDoesNotDropTheOthers() {
        let defaults = isolatedDefaults()
        let saved = #"""
        {"snapshots":{
        "bad":{"providerID":"bad","displayName":"Bad","refreshedAt":"2026-10-31T08:00:00Z","lines":[{"fromANewerBuild":{}}]},
        "good":{"providerID":"good","displayName":"Good","refreshedAt":"2026-10-31T08:00:00Z","lines":[]}}}
        """#
        defaults.set(Data(saved.utf8), forKey: "k")

        XCTAssertEqual(ProviderSnapshotCache(userDefaults: defaults, storageKey: "k").load().keys.sorted(), ["good"])
    }
}

final class ProviderSnapshotCacheEdgeTests: XCTestCase {
    private func load(_ json: String) -> [String: ProviderSnapshot] {
        let suite = "cairn.cache.edge.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(json.utf8), forKey: "k")
        return ProviderSnapshotCache(userDefaults: defaults, storageKey: "k").load()
    }

    private let good = #""good":{"providerID":"good","displayName":"Good","refreshedAt":"2026-10-31T08:00:00Z","lines":[]}"#

    func testEveryEntryUnreadableLoadsAsEmpty() {
        XCTAssertTrue(load(#"{"snapshots":{"a":{"nope":1},"b":5,"c":null}}"#).isEmpty)
    }

    func testAnEntryThatIsNotAnObjectDoesNotSpoilItsNeighbours() {
        XCTAssertEqual(load(#"{"snapshots":{"bad":"text",\#(good),"worse":[1,2]}}"#).keys.sorted(), ["good"])
    }

    func testAnEmptyOrMissingSnapshotTableLoadsAsEmpty() {
        XCTAssertTrue(load(#"{"snapshots":{}}"#).isEmpty)
        XCTAssertTrue(load(#"{"other":{}}"#).isEmpty)
        XCTAssertTrue(load(#"[]"#).isEmpty)
        XCTAssertTrue(load("").isEmpty)
    }

    func testAReadableEntryKeepsItsFieldsWhenAnotherIsDropped() throws {
        let loaded = load(#"{"snapshots":{"bad":{"providerID":7},\#(good)}}"#)
        let snapshot = try XCTUnwrap(loaded["good"])
        XCTAssertEqual(snapshot.displayName, "Good")
        XCTAssertEqual(snapshot.refreshedAt, Date(timeIntervalSince1970: 1_793_433_600))
        XCTAssertEqual(loaded.count, 1)
    }
}
