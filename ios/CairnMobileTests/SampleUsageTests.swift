import XCTest
@testable import CairnMobile

final class SampleUsageTests: XCTestCase {
    #if DEBUG
    func testTheSampleBoardHasAlexsProvidersAndTheAskedForTracks() {
        let now = Date(timeIntervalSince1970: 1_783_888_800) // a fixed instant so resets stay in the future
        let result = SampleUsage.fetchResult(now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(result.devices.count, 1)
        XCTAssertEqual(result.devices[0].snapshot.deviceName, "Alex’s MacBook Pro")
        let kinds = result.devices[0].snapshot.families.map(\.kind)
        XCTAssertEqual(kinds, ["claude", "codex", "antigravity", "copilot", "cursor", "mistral", "kagi"])

        let board = PhoneModels.board(result.devices[0].snapshot, now: now)
        XCTAssertTrue(board.usedUp.contains { $0.id == "codex-weekly" && $0.track.isEmptyTrack })
        XCTAssertTrue(board.runningOut.contains { $0.id == "claude-weekly" })
        XCTAssertTrue(board.pinned.contains { $0.id == "cursor-fast" })
        let bars = PhoneModels.menuBarSlots(result.devices[0].snapshot, now: now)
        XCTAssertTrue(bars.contains { $0.id == "codex-weekly" && $0.isEmptyTrack }, "used-up weekly should appear in the widget bars")
        XCTAssertLessThanOrEqual(bars.count, 4)

        let claudeWeekly = board.runningOut.first { $0.id == "claude-weekly" }
        XCTAssertNotNil(claudeWeekly?.paceMark)
        XCTAssertNotNil(claudeWeekly?.reset)

        let cards = PhoneModels.cards(result.devices[0].snapshot, now: now)
        XCTAssertEqual(cards.count, 7)
        XCTAssertTrue(cards.contains { $0.id == "codex-plus" && $0.weekly?.track.isEmptyTrack == true })
        XCTAssertTrue(result.combined.hasData)
        XCTAssertNotNil(result.combined.today)
        XCTAssertGreaterThan(result.combined.last30Tokens, 0)
        XCTAssertNotNil(result.combined.last30Spend)
        XCTAssertGreaterThan(result.combined.trend.count, 1)
    }

    func testTheSampleArgumentNameStaysStable() {
        XCTAssertEqual(SampleUsage.argument, "-CairnSampleData")
        XCTAssertFalse(ProcessInfo.processInfo.arguments.contains(SampleUsage.argument))
    }

    func testDebugScenesCoverEmptyLoadingErrorAndStaleReadings() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let zone = TimeZone(secondsFromGMT: 0)!

        let empty = SampleUsage.debugSnapshot(scene: .empty, now: now, timeZone: zone)
        XCTAssertEqual(empty.result?.devices.count, 0)
        XCTAssertNil(empty.lastError)
        XCTAssertFalse(empty.isLoading)

        let loading = SampleUsage.debugSnapshot(scene: .loading, now: now, timeZone: zone)
        XCTAssertTrue(loading.isLoading)
        XCTAssertNil(loading.lastRefreshAt)

        let error = SampleUsage.debugSnapshot(scene: .error, now: now, timeZone: zone)
        XCTAssertEqual(error.result?.devices.count, 0)
        XCTAssertEqual(error.lastError, UsageSyncReader.accountMessage(for: .temporarilyUnavailable))

        let signedOut = SampleUsage.debugSnapshot(scene: .signedOut, now: now, timeZone: zone)
        XCTAssertEqual(signedOut.lastError, UsageSyncReader.accountMessage(for: .noAccount))

        let stale = SampleUsage.debugSnapshot(scene: .stale, now: now, timeZone: zone)
        XCTAssertEqual(stale.result?.devices.count, 1)
        XCTAssertNil(stale.lastError)
        XCTAssertEqual(stale.lastRefreshAt, now.addingTimeInterval(-2 * 86_400))

        let offline = SampleUsage.debugSnapshot(scene: .offline, now: now, timeZone: zone)
        XCTAssertEqual(offline.result?.devices.count, 1)
        XCTAssertTrue(offline.isOffline)
        XCTAssertEqual(offline.lastError, "Cairn is offline. Showing the last reading from iCloud.")

        let unreadable = SampleUsage.debugSnapshot(scene: .unreadable, now: now, timeZone: zone)
        XCTAssertEqual(unreadable.result?.devices.count, 1)
        XCTAssertEqual(unreadable.lastError, UsageSyncReader.unreadableMessage)
    }

    @MainActor
    func testApplyingAnOfflineSceneLeavesStaleDevicesAndAnError() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let model = UsageCloudModel(watchesAccount: false)
        model.applyDebugScene(.offline, now: now)
        XCTAssertFalse(model.devices.isEmpty)
        XCTAssertTrue(model.isOffline)
        XCTAssertEqual(model.lastError, "Cairn is offline. Showing the last reading from iCloud.")
        XCTAssertEqual(model.lastRefreshAt, now.addingTimeInterval(-4 * 3_600))
    }

    @MainActor
    func testApplyingAnUnreadableSceneKeepsTheDevicesAndTheNotice() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let model = UsageCloudModel(watchesAccount: false)
        model.applyDebugScene(.unreadable, now: now)
        XCTAssertFalse(model.devices.isEmpty)
        XCTAssertFalse(model.isOffline)
        XCTAssertEqual(model.lastError, UsageSyncReader.unreadableMessage)
    }

    func testPacePhraseUsesEverydayLanguage() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        // 10 of 100 used after 90% of the window: under budget ("behind pace").
        XCTAssertEqual(
            MeterMath.pacePhrase(
                used: 10, limit: 100, resetsAt: now.addingTimeInterval(3_600),
                periodMs: 10 * 3_600 * 1000, fresh: false, now: now
            ),
            "behind pace"
        )
        // 95 of 100 used after 10% of the window: burning faster ("ahead of pace").
        XCTAssertEqual(
            MeterMath.pacePhrase(
                used: 95, limit: 100, resetsAt: now.addingTimeInterval(9 * 3_600),
                periodMs: 10 * 3_600 * 1000, fresh: false, now: now
            ),
            "ahead of pace"
        )
        XCTAssertNil(MeterMath.pacePhrase(used: 10, limit: 100, resetsAt: now, periodMs: 3_600_000, fresh: true, now: now))
    }

    func testPriorityAccessibilityMentionsPace() {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let result = SampleUsage.fetchResult(now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
        let board = PhoneModels.board(result.devices[0].snapshot, now: now)
        let spoken = board.runningOut.map(\.accessibility).joined(separator: " | ")
        XCTAssertTrue(
            spoken.contains("ahead of pace") || spoken.contains("behind pace") || spoken.contains("on pace"),
            spoken
        )
    }

    #endif
}
