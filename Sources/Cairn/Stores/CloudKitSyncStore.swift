import CloudKit
import Foundation
import Security

enum CloudKitSyncError: Error, LocalizedError, Equatable {
    case missingEntitlement
    case accountUnavailable(CKAccountStatus)

    var errorDescription: String? {
        switch self {
        case .missingEntitlement:
            "This Cairn build was signed without iCloud access, so it can’t publish to iCloud."
        case .accountUnavailable(.noAccount):
            "Sign in to iCloud on this Mac to publish usage to your iPhone."
        case .accountUnavailable(.restricted):
            "iCloud is restricted on this Mac by Screen Time or a profile."
        case .accountUnavailable(.temporarilyUnavailable):
            "iCloud is temporarily unavailable. Cairn will try again at the next refresh."
        case .accountUnavailable:
            "iCloud isn’t available right now. Cairn will try again at the next refresh."
        }
    }
}

/// One Mac's record: both payloads are written together and removed together.
struct SyncRecord: Sendable {
    var snapshot: SyncSnapshotDocument
    var history: SyncHistoryDocument
}

protocol SyncRecordPublishing: Sendable {
    func write(_ record: SyncRecord) async throws
    func delete(deviceID: String) async throws
}

/// Cairn's private CloudKit database: one `DeviceUsage` record per Mac in the `CairnUsage` zone.
///
/// Each Mac writes and deletes only the record named after its own device ID, so records never conflict
/// and a save is always last-writer-wins with itself. The Mac never reads other Macs' records; only the
/// iPhone app reads the zone.
actor CloudKitSyncStore: SyncRecordPublishing {
    static let zoneName = "CairnUsage"
    static let recordType = "DeviceUsage"
    static let snapshotKey = "snapshot"
    static let historyKey = "history"

    private let zoneID = CKRecordZone.ID(zoneName: CloudKitSyncStore.zoneName, ownerName: CKCurrentUserDefaultName)
    private let encoder: JSONEncoder
    private var container: CKContainer?
    private var zoneReady = false

    init() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        self.encoder = encoder
    }

    func write(_ record: SyncRecord) async throws {
        let database = try await database()
        try await ensureZone(in: database)
        let recordID = CKRecord.ID(recordName: record.snapshot.deviceID, zoneID: zoneID)
        let ckRecord = CKRecord(recordType: Self.recordType, recordID: recordID)
        ckRecord[Self.snapshotKey] = try encoder.encode(record.snapshot)
        ckRecord[Self.historyKey] = try encoder.encode(record.history)
        do {
            // Only this Mac writes this record, so overwriting it unconditionally never loses another
            // device's update.
            let (saveResults, _) = try await database.modifyRecords(saving: [ckRecord], deleting: [], savePolicy: .allKeys)
            for (_, result) in saveResults { _ = try result.get() }
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            // The user erased Cairn's iCloud data mid-run. Fail this write, and recreate the zone on the next.
            zoneReady = false
            throw error
        }
    }

    func delete(deviceID: String) async throws {
        let database = try await database()
        let recordID = CKRecord.ID(recordName: deviceID, zoneID: zoneID)
        do {
            let (_, deleteResults) = try await database.modifyRecords(saving: [], deleting: [recordID])
            for (_, result) in deleteResults {
                do { try result.get() } catch let error as CKError where error.code == .unknownItem {
                    // Nothing was published, which is the state a delete wants.
                }
            }
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
            // Same: there is no record to remove.
        }
    }

    private func database() async throws -> CKDatabase {
        let container = try resolvedContainer()
        let status = try await container.accountStatus()
        guard status == .available else { throw CloudKitSyncError.accountUnavailable(status) }
        return container.privateCloudDatabase
    }

    /// Takes the container from the signed entitlement, so the development and release builds land in
    /// their own containers. `CKContainer` raises an Objective-C exception Swift can't catch when the
    /// entitlement is missing, so an unsigned local build fails here with a friendly error instead.
    private func resolvedContainer() throws -> CKContainer {
        if let container { return container }
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil),
              let identifier = (value as? [String])?.first
        else { throw CloudKitSyncError.missingEntitlement }
        let resolved = CKContainer(identifier: identifier)
        container = resolved
        return resolved
    }

    private func ensureZone(in database: CKDatabase) async throws {
        guard !zoneReady else { return }
        _ = try await database.save(CKRecordZone(zoneID: zoneID))
        zoneReady = true
    }
}
