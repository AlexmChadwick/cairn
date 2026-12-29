import Foundation
import Observation

/// Publishes this Mac's dashboard to the user's private iCloud database for Cairn for iPhone. Off until
/// the user turns on Settings → General → Publish to iCloud. While it's on, the record is rewritten after
/// every refresh pass, about every five minutes. Turning it off removes the record; a removal that fails
/// is remembered and retried after each later pass, even across relaunches.
@MainActor
@Observable
final class ICloudPublisher {
    static let enabledKey = "iCloudPublishing"
    static let pendingRemovalKey = "iCloudPublishingPendingRemoval"

    typealias RecordFactory = @MainActor (_ deviceID: String, _ now: Date) -> SyncRecord

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: any SyncRecordPublishing
    @ObservationIgnored private let resolveDeviceID: () throws -> String
    @ObservationIgnored private let makeRecord: RecordFactory
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var deviceID: String?
    @ObservationIgnored private var writeInProgress = false
    @ObservationIgnored private var writeQueued = false

    private(set) var isEnabled: Bool
    private(set) var isPublishing = false
    private(set) var lastPublishedAt: Date?
    private(set) var lastError: String?
    /// This Mac's record is still in iCloud after the user turned publishing off.
    private(set) var isRemovalPending: Bool

    init(
        defaults: UserDefaults = .standard,
        store: any SyncRecordPublishing = CloudKitSyncStore(),
        deviceID: @escaping () throws -> String = SyncDeviceID.load,
        now: @escaping () -> Date = Date.init,
        makeRecord: @escaping RecordFactory
    ) {
        self.defaults = defaults
        self.store = store
        self.resolveDeviceID = deviceID
        self.now = now
        self.makeRecord = makeRecord
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        self.isRemovalPending = defaults.bool(forKey: Self.pendingRemovalKey)
    }

    func setEnabled(_ enabled: Bool) async {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        AppLog.info(.config, "iCloud publishing turned \(enabled ? "on" : "off")")
        if enabled {
            await publish()
        } else {
            await removeRecord()
        }
    }

    /// Runs after every refresh pass: publishes while on, and finishes a removal that failed while off.
    func refreshPassFinished() async {
        if isEnabled {
            await publish()
        } else if isRemovalPending {
            await removeRecord()
        }
    }

    /// Serializes saves: a save requested while one is in flight runs once after it, with the latest state,
    /// so an older payload can never land last.
    func publish() async {
        guard isEnabled else { return }
        if writeInProgress {
            writeQueued = true
            return
        }
        writeInProgress = true
        isPublishing = true
        repeat {
            writeQueued = false
            await performWrite()
        } while writeQueued && isEnabled
        writeInProgress = false
        isPublishing = false
    }

    private func performWrite() async {
        guard let deviceID = currentDeviceID() else { return }
        let record = makeRecord(deviceID, now())
        do {
            try await store.write(record)
            guard isEnabled else {
                // Turned off while this save was in flight, so its record may have landed after the removal.
                await removeRecord()
                return
            }
            lastPublishedAt = record.snapshot.updatedAt
            lastError = nil
            AppLog.info(.config, "iCloud publish ok (\(record.snapshot.families.count) providers, \(record.history.accounts.count) histories)")
        } catch {
            report(error, during: "publish")
        }
    }

    private func removeRecord() async {
        isRemovalPending = true
        defaults.set(true, forKey: Self.pendingRemovalKey)
        guard let deviceID = currentDeviceID() else { return }
        do {
            try await store.delete(deviceID: deviceID)
            isRemovalPending = false
            defaults.set(false, forKey: Self.pendingRemovalKey)
            lastPublishedAt = nil
            lastError = nil
            AppLog.info(.config, "iCloud record removed")
            // Turned back on while the removal was in flight: publish again so it can't leave the Mac missing.
            if isEnabled { await publish() }
        } catch {
            report(error, during: "removal")
        }
    }

    private func currentDeviceID() -> String? {
        if let deviceID { return deviceID }
        do {
            let resolved = try resolveDeviceID()
            deviceID = resolved
            return resolved
        } catch {
            AppLog.error(.config, "iCloud device ID unavailable: \(error.localizedDescription)")
            lastError = "Cairn couldn’t save this Mac’s iCloud identity, so it isn’t publishing. "
                + "Check that your Application Support folder is writable."
            return nil
        }
    }

    private func report(_ error: Error, during action: String) {
        AppLog.error(.config, "iCloud \(action) failed: \(error.localizedDescription)")
        if let error = error as? CloudKitSyncError {
            lastError = error.localizedDescription
        } else if action == "removal" {
            lastError = "Cairn couldn’t remove this Mac from iCloud yet. It will try again after the next refresh."
        } else {
            lastError = "Cairn couldn’t publish to iCloud. It will try again after the next refresh."
        }
    }
}

/// A random ID for this Mac's record, kept in Application Support so it survives a preferences reset and the
/// Mac keeps updating the same record.
enum SyncDeviceID {
    static func load() throws -> String {
        let fileManager = FileManager.default
        let folder = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(component: Bundle.main.bundleIdentifier ?? "com.alexmchadwick.cairn", directoryHint: .isDirectory)
        let file = folder.appending(component: "icloud-device-id")
        if let saved = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           UUID(uuidString: saved) != nil {
            return saved
        }
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let minted = UUID().uuidString
        try Data(minted.utf8).write(to: file, options: .atomic)
        return minted
    }
}
