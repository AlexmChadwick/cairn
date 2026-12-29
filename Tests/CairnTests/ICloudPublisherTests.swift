import XCTest
@testable import Cairn

private actor RecordingSyncStore: SyncRecordPublishing {
    private(set) var written: [SyncRecord] = []
    private(set) var deleted: [String] = []
    var failsRemoval = false

    func write(_ record: SyncRecord) async throws { written.append(record) }

    func delete(deviceID: String) async throws {
        if failsRemoval { throw URLError(.notConnectedToInternet) }
        deleted.append(deviceID)
    }

    func setFailsRemoval(_ fails: Bool) { failsRemoval = fails }
}

@MainActor
final class ICloudPublisherTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makePublisher(_ store: RecordingSyncStore, defaults: UserDefaults) -> ICloudPublisher {
        ICloudPublisher(defaults: defaults, store: store, deviceID: { "mac-1" }, now: { [now] in now }) { deviceID, now in
            SyncRecord(
                snapshot: SyncSnapshotDocument(
                    deviceID: deviceID, deviceName: "Studio", updatedAt: now,
                    display: .init(showUsageAs: "remaining", resetTimes: "relative", warning: 30, critical: 10,
                                   paceMarks: false, burningFast: true, useItOrLoseIt: true),
                    families: []
                ),
                history: SyncHistoryDocument(deviceID: deviceID, deviceName: "Studio", updatedAt: now, accounts: [])
            )
        }
    }

    func testNothingIsPublishedUntilTheUserTurnsItOn() async {
        let store = RecordingSyncStore()
        let publisher = makePublisher(store, defaults: isolatedDefaults())

        await publisher.refreshPassFinished()

        XCTAssertFalse(publisher.isEnabled)
        let written = await store.written
        XCTAssertTrue(written.isEmpty)
    }

    func testTurningItOnPublishesAndEveryRefreshPassPublishesAgain() async {
        let store = RecordingSyncStore()
        let defaults = isolatedDefaults()
        let publisher = makePublisher(store, defaults: defaults)

        await publisher.setEnabled(true)
        await publisher.refreshPassFinished()

        let written = await store.written
        XCTAssertEqual(written.map(\.snapshot.deviceID), ["mac-1", "mac-1"])
        XCTAssertEqual(publisher.lastPublishedAt, now)
        XCTAssertTrue(defaults.bool(forKey: ICloudPublisher.enabledKey))
    }

    func testTurningItOffRemovesThisMacsRecord() async {
        let store = RecordingSyncStore()
        let publisher = makePublisher(store, defaults: isolatedDefaults())

        await publisher.setEnabled(true)
        await publisher.setEnabled(false)
        await publisher.refreshPassFinished()

        let deleted = await store.deleted
        let written = await store.written
        XCTAssertEqual(deleted, ["mac-1"])
        XCTAssertEqual(written.count, 1)
        XCTAssertFalse(publisher.isRemovalPending)
        XCTAssertNil(publisher.lastPublishedAt)
    }

    func testAFailedRemovalIsRetriedAfterLaterPassesEvenAfterARelaunch() async {
        let store = RecordingSyncStore()
        let defaults = isolatedDefaults()
        let first = makePublisher(store, defaults: defaults)
        await first.setEnabled(true)
        await store.setFailsRemoval(true)

        await first.setEnabled(false)
        XCTAssertTrue(first.isRemovalPending)
        XCTAssertNotNil(first.lastError)

        await store.setFailsRemoval(false)
        let relaunched = makePublisher(store, defaults: defaults)
        XCTAssertTrue(relaunched.isRemovalPending)
        await relaunched.refreshPassFinished()

        let deleted = await store.deleted
        XCTAssertEqual(deleted, ["mac-1"])
        XCTAssertFalse(relaunched.isRemovalPending)
        XCTAssertNil(relaunched.lastError)
    }
}
