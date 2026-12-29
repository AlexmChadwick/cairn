import CloudKit
import Foundation
import os

/// One synced Mac. The snapshot is what the phone shows. History rides along for the combined totals.
struct DeviceUsage: Identifiable, Equatable, Sendable {
    var snapshot: SnapshotDocument
    var history: HistoryDocument?

    var id: String { snapshot.deviceID }
}

/// Today, yesterday, and the last 30 days, summed from every Mac’s history. Nothing here is priced.
struct CombinedUsage: Equatable, Sendable {
    struct Day: Equatable, Sendable, Identifiable {
        var date: String
        var tokens: Double
        var spend: Double?

        var id: String { date }
    }

    var today: Day?
    var yesterday: Day?
    var last30Spend: Double?
    var last30Tokens: Double
    var trend: [Day]

    var hasData: Bool {
        !trend.isEmpty || last30Spend != nil || last30Tokens > 0 || today != nil || yesterday != nil
    }
}

enum UsageSyncError: Error, LocalizedError {
    case missingEntitlement

    var errorDescription: String? {
        switch self {
        case .missingEntitlement:
            "This Cairn build was signed without iCloud access, so it can’t read usage from iCloud. Install a build that is signed with iCloud enabled."
        }
    }
}

/// Read-only consumer of Cairn’s private CloudKit database, shared by the app and the widget extension.
/// Each Mac writes only its own record. This type never saves or deletes.
struct UsageSyncReader: Sendable {
    static let zoneName = "CairnUsage"
    static let historyKey = "history"
    static let snapshotKey = "snapshot"
    /// A payload timestamp further ahead than this is the Mac's clock, not a newer publish.
    /// Records that agree with the phone win over one that is this far in the future.
    static let clockSkewSlack: TimeInterval = 24 * 60 * 60

    #if DEBUG
    static let containerID = "iCloud.com.alexmchadwick.cairn.dev"
    #else
    static let containerID = "iCloud.com.alexmchadwick.cairn"
    #endif

    struct FetchResult: Equatable, Sendable {
        var devices: [DeviceUsage] = []
        var combined = CombinedUsage(today: nil, yesterday: nil, last30Spend: nil, last30Tokens: 0, trend: [])
        var unreadableNotice: String?
        var unreadableHistories = 0
        var historyCount = 0
    }

    private let log: Logger

    init(logCategory: String = "sync") {
        log = Logger(subsystem: "com.alexmchadwick.cairn.mobile", category: logCategory)
    }

    func accountStatus() async throws -> CKAccountStatus {
        try await resolvedContainer().accountStatus()
    }

    /// Shown when a record is newer than this app understands, or damaged. Updating is the only fix.
    static let unreadableMessage = "Some synced usage couldn’t be read. It may come from a newer version of Cairn. Update Cairn on this iPhone and your Macs."

    static func accountMessage(for status: CKAccountStatus) -> String? {
        switch status {
        case .available: nil
        case .noAccount: "Sign in to iCloud on this iPhone to see your usage."
        case .restricted: "iCloud is restricted on this iPhone by Screen Time or a device profile. Allow iCloud in Settings, then tap Refresh."
        case .temporarilyUnavailable: "iCloud is temporarily unavailable. Cairn will try again when you reopen it, or tap Refresh."
        case .couldNotDetermine: "Cairn couldn’t check your iCloud status. Tap Refresh to try again."
        @unknown default: "iCloud is not available right now. Tap Refresh to try again."
        }
    }

    /// A missing zone (no Mac has published, or the iCloud data was erased) is an empty result.
    func fetchUsage(now: Date = Date(), timeZone: TimeZone = .current) async throws -> FetchResult {
        let container = try resolvedContainer()
        do {
            let records = try await fetchAllRecords(in: container.privateCloudDatabase)
            return Self.apply(records, now: now, timeZone: timeZone, log: log)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            return FetchResult()
        }
    }

    static func combine(_ histories: [HistoryDocument], now: Date, timeZone: TimeZone = .current) -> CombinedUsage {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = dayFormatter(timeZone)
        let todayKey = formatter.string(from: now)
        let yesterdayKey = calendar.date(byAdding: .day, value: -1, to: now).map { formatter.string(from: $0) }
        let orderedWindow: [String] = (0...30).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: now).map { formatter.string(from: $0) }
        }
        let window = Set(orderedWindow)

        var tokens: [String: Double] = [:]
        var spend: [String: Double] = [:]
        var sawSpend: Set<String> = []
        for document in histories {
            for account in document.accounts {
                let zone = TimeZone(identifier: account.timeZone) ?? timeZone
                for (day, totals) in account.days {
                    let dayTokens = totals.tokens ?? 0
                    let daySpend = totals.spend
                    guard dayTokens > 0 || (daySpend ?? 0) > 0 else { continue }
                    guard let bucket = SyncWire.phoneDay(
                        forHistoryDay: day, accountTimeZone: zone, phoneTimeZone: timeZone, now: now
                    ), window.contains(bucket) else { continue }
                    tokens[bucket, default: 0] += dayTokens
                    if let daySpend {
                        spend[bucket, default: 0] += daySpend
                        sawSpend.insert(bucket)
                    }
                }
            }
        }

        func day(_ key: String?) -> CombinedUsage.Day? {
            guard let key else { return nil }
            let dayTokens = tokens[key] ?? 0
            let daySpend = sawSpend.contains(key) ? spend[key] : nil
            guard dayTokens > 0 || daySpend != nil else { return nil }
            return CombinedUsage.Day(date: key, tokens: dayTokens, spend: daySpend)
        }

        let trend = tokens.values.contains(where: { $0 > 0 })
            ? orderedWindow.map { key in
                CombinedUsage.Day(date: key, tokens: tokens[key] ?? 0, spend: sawSpend.contains(key) ? spend[key] : nil)
            }
            : []
        return CombinedUsage(
            today: day(todayKey),
            yesterday: day(yesterdayKey),
            last30Spend: sawSpend.isEmpty ? nil : spend.values.reduce(0, +),
            last30Tokens: tokens.values.reduce(0, +),
            trend: trend
        )
    }

    static func dayFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        return formatter
    }

    /// Uses the signed container identifier. `CKContainer` raises an Objective-C exception Swift
    /// can’t catch when the entitlement is missing, so an unsigned local build fails here instead.
    /// SecTask is exported by Security on iOS but is not in the public headers, so the calls are
    /// bound by symbol name.
    private func resolvedContainer() throws -> CKContainer {
        guard let task = SecTaskCreateFromSelf(nil)?.takeRetainedValue(),
              let value = SecTaskCopyValueForEntitlement(
                task, "com.apple.developer.icloud-container-identifiers" as CFString, nil)?.takeRetainedValue(),
              let identifier = (value as? [String])?.first, !identifier.isEmpty
        else { throw UsageSyncError.missingEntitlement }
        return CKContainer(identifier: identifier)
    }

    private func fetchAllRecords(in database: CKDatabase) async throws -> [CKRecord] {
        let zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        var records: [CKRecord] = []
        var token: CKServerChangeToken?
        while true {
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            for (_, result) in changes.modificationResultsByID {
                records.append(try result.get().record)
            }
            token = changes.changeToken
            if !changes.moreComing { break }
        }
        return records
    }

    private static func decodePayload<T: Decodable>(_ type: T.Type, record: CKRecord, key: String, decoder: JSONDecoder, log: Logger? = nil) -> T? {
        guard let data = record[key] as? Data else {
            log?.warning("record \(record.recordID.recordName, privacy: .public) has no \(key, privacy: .public) payload")
            return nil
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            log?.warning("record \(record.recordID.recordName, privacy: .public) \(key, privacy: .public) payload undecodable")
            return nil
        }
    }

    static func apply(_ records: [CKRecord], now: Date = Date(), timeZone: TimeZone = .current, log: Logger? = nil) -> FetchResult {
        let decoder = SyncWire.decoder()
        var snapshots: [SnapshotDocument] = []
        var histories: [HistoryDocument] = []
        var unreadableHistories = 0
        var unreadableSnapshots = 0
        for record in records {
            let hasSnapshot = record[Self.snapshotKey] != nil
            let hasHistory = record[Self.historyKey] != nil
            guard hasSnapshot || hasHistory else { continue }
            if hasHistory {
                if let history = validatedHistory(from: record, decoder: decoder, log: log) {
                    histories.append(history)
                } else {
                    unreadableHistories += 1
                }
            }
            if hasSnapshot {
                if let snapshot = decodePayload(SnapshotDocument.self, record: record, key: Self.snapshotKey, decoder: decoder, log: log),
                   SyncWire.snapshotSchemas.contains(snapshot.schema), SyncWire.isValid(snapshot) {
                    snapshots.append(snapshot)
                } else {
                    unreadableSnapshots += 1
                }
            }
        }
        let newestSnapshots = Dictionary(grouping: snapshots, by: \.deviceID)
            .compactMap { _, list in preferred(list, date: \.updatedAt, now: now) }
        let newestHistories = Dictionary(grouping: histories, by: \.deviceID)
            .compactMap { _, list in preferred(list, date: \.updatedAt, now: now) }
        let historyByDevice = Dictionary(newestHistories.map { ($0.deviceID, $0) }, uniquingKeysWith: { a, _ in a })
        let horizon = now.addingTimeInterval(Self.clockSkewSlack)
        let devices = newestSnapshots.map { snapshot in
            DeviceUsage(snapshot: snapshot, history: historyByDevice[snapshot.deviceID])
        }.sorted { lhs, rhs in
            let lhsPlausible = lhs.snapshot.updatedAt <= horizon
            let rhsPlausible = rhs.snapshot.updatedAt <= horizon
            if lhsPlausible != rhsPlausible { return lhsPlausible }
            if lhs.snapshot.updatedAt != rhs.snapshot.updatedAt {
                return lhsPlausible
                    ? lhs.snapshot.updatedAt > rhs.snapshot.updatedAt
                    : lhs.snapshot.updatedAt < rhs.snapshot.updatedAt
            }
            return lhs.snapshot.deviceID < rhs.snapshot.deviceID
        }
        let unreadable = unreadableHistories + unreadableSnapshots
        let notice = unreadable == 0 ? nil :
            UsageSyncReader.unreadableMessage
        return FetchResult(
            devices: devices,
            combined: Self.combine(newestHistories, now: now, timeZone: timeZone),
            unreadableNotice: notice,
            unreadableHistories: unreadableHistories,
            historyCount: newestHistories.count
        )
    }

    /// The newest payload whose timestamp is not more than a day ahead of `now`.
    /// When every copy is that far ahead, the newest of those is kept so a lone fast clock still shows.
    private static func preferred<T>(_ items: [T], date: (T) -> Date, now: Date) -> T? {
        let horizon = now.addingTimeInterval(clockSkewSlack)
        let plausible = items.filter { date($0) <= horizon }
        return (plausible.isEmpty ? items : plausible).max(by: { date($0) < date($1) })
    }

    private static func validatedHistory(from record: CKRecord, decoder: JSONDecoder, log: Logger? = nil) -> HistoryDocument? {
        guard let decoded = decodePayload(HistoryDocument.self, record: record, key: Self.historyKey, decoder: decoder, log: log),
              SyncWire.historySchemas.contains(decoded.schema), SyncWire.isValid(decoded)
        else { return nil }
        return decoded
    }
}

@_silgen_name("SecTaskCreateFromSelf")
private func SecTaskCreateFromSelf(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?

@_silgen_name("SecTaskCopyValueForEntitlement")
private func SecTaskCopyValueForEntitlement(
    _ task: AnyObject,
    _ entitlement: CFString,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Unmanaged<AnyObject>?

