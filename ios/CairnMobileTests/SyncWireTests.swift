import CloudKit
import XCTest
@testable import CairnMobile

final class SyncWireTests: XCTestCase {
    func testSnapshotDecodesTheMacWireAndDropsCredentialKeys() throws {
        let snapshot = try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(Self.snapshotJSON.utf8))

        XCTAssertEqual(snapshot.schema, "cairn.snapshot.v1")
        XCTAssertTrue(SyncWire.snapshotSchemas.contains(snapshot.schema))
        XCTAssertTrue(SyncWire.isValid(snapshot))
        XCTAssertEqual(snapshot.deviceName, "Studio")
        XCTAssertEqual(snapshot.display.showUsageAs, "remaining")
        XCTAssertEqual(snapshot.display.warning, 30)
        XCTAssertEqual(snapshot.families.map(\.kind), ["claude"])
        let account = try XCTUnwrap(snapshot.families.first?.accounts.first)
        XCTAssertEqual(account.label, "Work")
        XCTAssertEqual(account.plan, "Max")
        XCTAssertEqual(account.lines.map(\.title), ["Weekly"])
        XCTAssertEqual(account.lines[0].used, 100)
        XCTAssertEqual(account.lines[0].leftText, "0%")
        XCTAssertTrue(Self.snapshotJSON.contains("sk-secret"))
        XCTAssertFalse(storedText(snapshot).contains("sk-secret"))
    }

    func testANewerSchemaIsRecognizedAsUnreadable() throws {
        let data = Data(Self.snapshotJSON.replacingOccurrences(of: "cairn.snapshot.v1", with: "cairn.snapshot.v2").utf8)
        let snapshot = try SyncWire.decoder().decode(SnapshotDocument.self, from: data)
        XCTAssertFalse(SyncWire.snapshotSchemas.contains(snapshot.schema))
    }

    func testAMissingDeviceIDDoesNotDecode() {
        let json = Self.snapshotJSON.replacingOccurrences(of: "\"deviceID\": \"mac-1\",", with: "")
        XCTAssertThrowsError(try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(json.utf8)))
    }

    func testHistoryDecodesProviderDaysAndRejectsAnImpossibleDate() throws {
        let history = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(Self.historyJSON.utf8))
        XCTAssertEqual(history.schema, "cairn.history.v1")
        XCTAssertTrue(SyncWire.isValid(history))
        XCTAssertEqual(history.accounts[0].days["2026-11-09"]?.tokens, 4_000)
        XCTAssertEqual(history.accounts[0].days["2026-11-09"]?.spend, 1.25)
        XCTAssertEqual(history.accounts[0].days["2026-11-09"]?.values["mystery"], 3)

        var broken = history
        broken.accounts[0].days["2026-99-99"] = DayTotals(values: ["tokens": 1])
        XCTAssertFalse(SyncWire.isValid(broken))

        var negative = history
        negative.accounts[0].days["2026-11-09"] = DayTotals(values: ["tokens": -1])
        XCTAssertFalse(SyncWire.isValid(negative))
    }

    func testCombinedTotalsSumProviderDaysAndSkipEmptyOnes() throws {
        let history = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(Self.historyJSON.utf8))
        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!

        let combined = UsageSyncReader.combine([history], now: now, timeZone: zone.timeZone)

        XCTAssertEqual(combined.today?.tokens, 4_000)
        XCTAssertEqual(combined.today?.spend, 1.25)
        XCTAssertNil(combined.yesterday, "a zero token day is not usage")
        XCTAssertEqual(combined.last30Tokens, 4_000)
        XCTAssertEqual(combined.last30Spend, 1.25)
        XCTAssertEqual(combined.trend.count, 31)
    }

    func testSnapshotRejectsNegativeUsedAmount() throws {
        var snapshot = try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(Self.snapshotJSON.utf8))
        XCTAssertTrue(SyncWire.isValid(snapshot))
        snapshot.families[0].accounts[0].lines[0].used = -5
        XCTAssertFalse(SyncWire.isValid(snapshot))
    }

    func testDayKeyRejectsNonDigitsAndSigns() {
        XCTAssertTrue(SyncWire.isDayKey("2026-11-09"))
        XCTAssertFalse(SyncWire.isDayKey("+026-11-09"))
        XCTAssertFalse(SyncWire.isDayKey("2026-1a-09"))
        XCTAssertFalse(SyncWire.isDayKey("2026-11-0b"))
        XCTAssertFalse(SyncWire.isDayKey("2026-02-31"))
        XCTAssertFalse(SyncWire.isDayKey("year-mo-da"))
        XCTAssertFalse(SyncWire.isDayKey(""))
    }

    func testApplyDeduplicatesMultipleRecordsForSameMacKeepingNewest() throws {
        let snapshot1JSON = Self.snapshotJSON.replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-09T10:00:00Z")
        let snapshot2JSON = Self.snapshotJSON.replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-09T12:00:00Z")
        let history1JSON = Self.historyJSON
            .replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-09T10:00:00Z")
            .replacingOccurrences(of: "4000", with: "1000")
        let history2JSON = Self.historyJSON.replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-09T12:00:00Z")

        let record1 = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-1"))
        record1[UsageSyncReader.snapshotKey] = Data(snapshot1JSON.utf8)
        record1[UsageSyncReader.historyKey] = Data(history1JSON.utf8)

        let record2 = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-1-updated"))
        record2[UsageSyncReader.snapshotKey] = Data(snapshot2JSON.utf8)
        record2[UsageSyncReader.historyKey] = Data(history2JSON.utf8)

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!

        let result = UsageSyncReader.apply([record1, record2], now: now, timeZone: zone.timeZone)

        XCTAssertEqual(result.devices.count, 1, "Duplicate device records should be deduplicated")
        let device = try XCTUnwrap(result.devices.first)
        let newestSnapshot = try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(snapshot2JSON.utf8))
        let newestHistory = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(history2JSON.utf8))
        XCTAssertEqual(device.snapshot, newestSnapshot)
        XCTAssertEqual(device.history, newestHistory)
        XCTAssertEqual(result.historyCount, 1)
        XCTAssertEqual(result.combined.today?.tokens, 4_000)
        XCTAssertEqual(result, UsageSyncReader.apply([record2, record1], now: now, timeZone: zone.timeZone))
    }

    func testApplySumsCombinedUsageAcrossMultipleDistinctMacs() throws {
        let mac1Snapshot = Self.snapshotJSON
        let mac2Snapshot = Self.snapshotJSON
            .replacingOccurrences(of: "\"mac-1\"", with: "\"mac-2\"")
            .replacingOccurrences(of: "\"Studio\"", with: "\"Air\"")

        let mac1History = Self.historyJSON
        let mac2History = Self.historyJSON
            .replacingOccurrences(of: "\"mac-1\"", with: "\"mac-2\"")
            .replacingOccurrences(of: "4000", with: "6000")
            .replacingOccurrences(of: "1.25", with: "2.50")

        let record1 = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-1"))
        record1[UsageSyncReader.snapshotKey] = Data(mac1Snapshot.utf8)
        record1[UsageSyncReader.historyKey] = Data(mac1History.utf8)

        let record2 = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-2"))
        record2[UsageSyncReader.snapshotKey] = Data(mac2Snapshot.utf8)
        record2[UsageSyncReader.historyKey] = Data(mac2History.utf8)

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!

        let result = UsageSyncReader.apply([record2, record1], now: now, timeZone: zone.timeZone)

        XCTAssertEqual(result.devices.map(\.id), ["mac-1", "mac-2"])
        XCTAssertEqual(result.historyCount, 2)
        XCTAssertEqual(result.combined.today?.tokens, 10_000)
        XCTAssertEqual(result.combined.today?.spend, 3.75)
    }

    func testApplyIgnoresRecordsWithNoPayloads() {
        let emptyRecord = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "empty"))
        let result = UsageSyncReader.apply([emptyRecord])
        XCTAssertTrue(result.devices.isEmpty)
        XCTAssertNil(result.unreadableNotice)
        XCTAssertEqual(result.unreadableHistories, 0)
    }

    func testApplyCountsUnreadableSnapshotsAndHistories() {
        let corruptRecord = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "corrupt"))
        corruptRecord[UsageSyncReader.snapshotKey] = Data("corrupt-bytes".utf8)
        corruptRecord[UsageSyncReader.historyKey] = Data("corrupt-bytes".utf8)

        let result = UsageSyncReader.apply([corruptRecord])
        XCTAssertTrue(result.devices.isEmpty)
        XCTAssertNotNil(result.unreadableNotice)
        XCTAssertEqual(result.unreadableHistories, 1)
        XCTAssertEqual(result.unreadableNotice, UsageSyncReader.unreadableMessage)
    }

    func testATruncatedSnapshotIsUnreadableAndDoesNotHideAGoodMac() throws {
        let truncated = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "truncated"))
        truncated[UsageSyncReader.snapshotKey] = Data(Self.snapshotJSON.prefix(Self.snapshotJSON.count / 2).utf8)
        let good = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "good"))
        good[UsageSyncReader.snapshotKey] = Data(Self.snapshotJSON.utf8)

        let result = UsageSyncReader.apply([truncated, good])

        XCTAssertEqual(result.devices.map(\.id), ["mac-1"])
        XCTAssertEqual(result.unreadableNotice, UsageSyncReader.unreadableMessage)
    }

    func testAnUnknownLineKindStillDecodesAsText() throws {
        let json = Self.snapshotJSON.replacingOccurrences(of: "\"kind\": \"percent\"", with: "\"kind\": \"somethingNew\"")
        let snapshot = try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(json.utf8))

        XCTAssertEqual(snapshot.families.first?.accounts.first?.lines.first?.kind, "somethingNew")
        XCTAssertTrue(SyncWire.isValid(snapshot))
    }

    func testCombineFiltersOutFutureDayUsageFromClockSkew() throws {
        let futureHistoryJSON = """
        {
          "accounts": [
            {
              "days": {
                "2026-11-09": { "values": { "tokens": 1000 } },
                "2026-11-15": { "values": { "tokens": 9999 } }
              },
              "id": "claude-work",
              "kind": "claude",
              "timeZone": "America/New_York"
            }
          ],
          "deviceID": "mac-1",
          "deviceName": "Studio",
          "schema": "cairn.history.v1",
          "updatedAt": "2026-11-09T16:00:00Z"
        }
        """
        let history = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(futureHistoryJSON.utf8))
        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!

        let combined = UsageSyncReader.combine([history], now: now, timeZone: zone.timeZone)
        XCTAssertEqual(combined.today?.tokens, 1000)
        XCTAssertEqual(combined.last30Tokens, 1000, "Future days from clock skew should not be included in window totals")
    }

    func testCombineCountsAProviderDayThatHasStartedInItsOwnZone() throws {
        let tokyo = """
        {
          "accounts": [
            {
              "days": {
                "2026-11-10": { "values": { "tokens": 5000, "spend": 2 } },
                "2026-11-16": { "values": { "tokens": 9999 } }
              },
              "id": "claude-work",
              "kind": "claude",
              "timeZone": "Asia/Tokyo"
            }
          ],
          "deviceID": "mac-1",
          "deviceName": "Studio",
          "schema": "cairn.history.v1",
          "updatedAt": "2026-11-09T16:00:00Z"
        }
        """
        let history = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(tokyo.utf8))
        var phone = Calendar(identifier: .gregorian)
        phone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = phone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!
        XCTAssertTrue(SyncWire.isValid(history))

        let combined = UsageSyncReader.combine([history], now: now, timeZone: phone.timeZone)

        XCTAssertEqual(combined.today?.tokens, 5_000, "Tokyo's 10 November has already started at noon in New York")
        XCTAssertEqual(combined.today?.spend, 2)
        XCTAssertEqual(combined.last30Tokens, 5_000)
        XCTAssertNil(combined.yesterday)
    }

    func testCombineLeavesOutADayKeyThatHasNotStartedInTheProviderZone() throws {
        let ahead = """
        {
          "accounts": [
            {
              "days": {
                "2026-11-09": { "values": { "tokens": 3000 } },
                "2026-11-10": { "values": { "tokens": 8000 } }
              },
              "id": "claude-work",
              "kind": "claude",
              "timeZone": "America/New_York"
            }
          ],
          "deviceID": "mac-1",
          "deviceName": "Studio",
          "schema": "cairn.history.v1",
          "updatedAt": "2026-11-09T16:00:00Z"
        }
        """
        let history = try SyncWire.decoder().decode(HistoryDocument.self, from: Data(ahead.utf8))
        var phone = Calendar(identifier: .gregorian)
        phone.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = phone.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 2))!

        let combined = UsageSyncReader.combine([history], now: now, timeZone: phone.timeZone)

        XCTAssertEqual(combined.today?.tokens, 3_000)
        XCTAssertEqual(combined.last30Tokens, 3_000, "New York's 10 November has not started at 02:00 in Tokyo")
        XCTAssertNil(SyncWire.phoneDay(
            forHistoryDay: "2026-02-31",
            accountTimeZone: phone.timeZone,
            phoneTimeZone: phone.timeZone,
            now: now
        ))
        XCTAssertNil(SyncWire.phoneDay(
            forHistoryDay: "2100-02-29",
            accountTimeZone: TimeZone(secondsFromGMT: 0)!,
            phoneTimeZone: TimeZone(secondsFromGMT: 0)!,
            now: now
        ))
    }

    /// Samoa skipped 30 December 2011 when it crossed the date line, so that key is a real Gregorian day
    /// (it passes `isDayKey`) that never happened there. Only the round-trip check in `startOfDay` can
    /// refuse it, and the days on either side must still resolve.
    func testStartOfDayRefusesAPastDayThatNeverHappenedInADaylightSavingZone() throws {
        let apia = try XCTUnwrap(TimeZone(identifier: "Pacific/Apia"))
        XCTAssertTrue(SyncWire.isDayKey("2011-12-30"))
        XCTAssertNil(SyncWire.startOfDay("2011-12-30", timeZone: apia))
        XCTAssertNotNil(SyncWire.startOfDay("2011-12-29", timeZone: apia))
        XCTAssertNotNil(SyncWire.startOfDay("2011-12-31", timeZone: apia))
        XCTAssertNotNil(SyncWire.startOfDay("2011-12-30", timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: 0))))

        var phone = Calendar(identifier: .gregorian)
        phone.timeZone = apia
        let now = try XCTUnwrap(phone.date(from: DateComponents(year: 2012, month: 1, day: 5, hour: 12)))
        XCTAssertNil(SyncWire.phoneDay(forHistoryDay: "2011-12-30", accountTimeZone: apia, phoneTimeZone: apia, now: now))
    }

    func testApplyReadsAPartialRecordAndDoesNotCallTheMissingFieldUnreadable() throws {
        let snapshotOnly = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "snapshot-only"))
        snapshotOnly[UsageSyncReader.snapshotKey] = Data(Self.snapshotJSON.utf8)

        let historyOnly = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "history-only"))
        let historyJSON = Self.historyJSON.replacingOccurrences(of: "\"mac-1\"", with: "\"mac-2\"")
        historyOnly[UsageSyncReader.historyKey] = Data(historyJSON.utf8)

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!
        let result = UsageSyncReader.apply([snapshotOnly, historyOnly], now: now, timeZone: zone.timeZone)

        XCTAssertEqual(result.devices.map(\.id), ["mac-1"])
        XCTAssertNil(result.devices.first?.history)
        XCTAssertNil(result.unreadableNotice)
        XCTAssertEqual(result.unreadableHistories, 0)
        XCTAssertEqual(result.historyCount, 1)
        XCTAssertEqual(result.combined.today?.tokens, 4_000)
    }

    func testApplyPrefersAClockThatAgreesWithThePhoneOverAFarFutureCopy() throws {
        let futureSnapshot = Self.snapshotJSON.replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-15T16:00:00Z")
        let futureHistory = Self.historyJSON
            .replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-15T16:00:00Z")
            .replacingOccurrences(of: "4000", with: "111")
        let plausible = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-plausible"))
        plausible[UsageSyncReader.snapshotKey] = Data(Self.snapshotJSON.utf8)
        plausible[UsageSyncReader.historyKey] = Data(Self.historyJSON.utf8)
        let ahead = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-ahead"))
        ahead[UsageSyncReader.snapshotKey] = Data(futureSnapshot.utf8)
        ahead[UsageSyncReader.historyKey] = Data(futureHistory.utf8)

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!
        let result = UsageSyncReader.apply([ahead, plausible], now: now, timeZone: zone.timeZone)

        let device = try XCTUnwrap(result.devices.first)
        XCTAssertEqual(device.snapshot.updatedAt, try SyncWire.decoder().decode(SnapshotDocument.self, from: Data(Self.snapshotJSON.utf8)).updatedAt)
        XCTAssertEqual(result.combined.today?.tokens, 4_000)
        XCTAssertEqual(result.historyCount, 1)

        let onlyAhead = UsageSyncReader.apply([ahead], now: now, timeZone: zone.timeZone)
        XCTAssertEqual(onlyAhead.devices.count, 1, "a lone fast clock still publishes")
        XCTAssertEqual(onlyAhead.combined.today?.tokens, 111)
    }

    func testApplyOrdersAFarFutureMacBehindOneWhoseClockAgrees() throws {
        let futureSnapshot = Self.snapshotJSON
            .replacingOccurrences(of: "\"mac-1\"", with: "\"mac-z\"")
            .replacingOccurrences(of: "2026-11-09T16:00:00Z", with: "2026-11-15T16:00:00Z")
        let current = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-1"))
        current[UsageSyncReader.snapshotKey] = Data(Self.snapshotJSON.utf8)
        let ahead = CKRecord(recordType: "DeviceUsage", recordID: CKRecord.ID(recordName: "mac-z"))
        ahead[UsageSyncReader.snapshotKey] = Data(futureSnapshot.utf8)

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "America/New_York")!
        let now = zone.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 12))!
        let result = UsageSyncReader.apply([ahead, current], now: now, timeZone: zone.timeZone)

        XCTAssertEqual(result.devices.map(\.id), ["mac-1", "mac-z"])
        XCTAssertNil(result.unreadableNotice)
    }

    private func storedText(_ snapshot: SnapshotDocument) -> String {
        var parts = [snapshot.deviceID, snapshot.deviceName, snapshot.schema]
        for family in snapshot.families {
            parts.append(family.kind)
            parts.append(family.name)
            for account in family.accounts {
                parts.append(contentsOf: [account.id, account.label, account.plan, account.problem].compactMap { $0 })
                for line in account.lines {
                    let fields = [line.id, line.title, line.kind, line.usedText, line.leftText, line.sessionStart]
                    parts.append(contentsOf: fields.compactMap { $0 })
                    parts.append(contentsOf: line.figures ?? [])
                }
            }
        }
        return parts.joined(separator: " ")
    }

    private static let snapshotJSON = """
    {
      "deviceID": "mac-1",
      "deviceName": "Studio",
      "display": {
        "burningFast": true,
        "critical": 10,
        "paceMarks": true,
        "resetTimes": "relative",
        "showUsageAs": "remaining",
        "useItOrLoseIt": true,
        "warning": 30
      },
      "families": [
        {
          "accounts": [
            {
              "apiKey": "sk-secret-work",
              "credential": "sk-secret-token",
              "id": "claude-work",
              "isWaiting": false,
              "label": "Work",
              "lines": [
                {
                  "balance": null,
                  "figures": null,
                  "id": "weekly",
                  "isBurningFast": false,
                  "isPinned": false,
                  "kind": "percent",
                  "leftText": "0%",
                  "limit": 100,
                  "periodDurationMs": 604800000,
                  "resetsAt": "2026-11-09T19:00:00Z",
                  "secret": "sk-secret-line",
                  "sessionStart": null,
                  "title": "Weekly",
                  "used": 100,
                  "usedText": "100%"
                }
              ],
              "plan": "Max",
              "problem": null,
              "refreshedAt": "2026-11-09T16:00:00Z"
            }
          ],
          "kind": "claude",
          "name": "Claude"
        }
      ],
      "schema": "cairn.snapshot.v1",
      "updatedAt": "2026-11-09T16:00:00Z"
    }
    """

    private static let historyJSON = """
    {
      "accounts": [
        {
          "days": {
            "2026-11-08": { "values": { "tokens": 0 } },
            "2026-11-09": { "values": { "mystery": 3, "spend": 1.25, "tokens": 4000 } }
          },
          "id": "claude-work",
          "kind": "claude",
          "timeZone": "America/New_York"
        }
      ],
      "deviceID": "mac-1",
      "deviceName": "Studio",
      "schema": "cairn.history.v1",
      "updatedAt": "2026-11-09T16:00:00Z"
    }
    """
}
