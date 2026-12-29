import Foundation

struct ProviderSnapshotCache {
    private struct Payload: Codable {
        var snapshots: [String: ProviderSnapshot]
    }

    /// Reads one entry on its own, so a single unreadable snapshot (a line kind from a newer build, a
    /// damaged value) does not take the other accounts' readings with it.
    private struct Entry: Decodable {
        let snapshot: ProviderSnapshot?

        init(from decoder: Decoder) throws {
            snapshot = try? ProviderSnapshot(from: decoder)
        }
    }

    private struct LossyPayload: Decodable {
        var snapshots: [String: Entry]
    }

    private let userDefaults: UserDefaults
    private let storageKey: String

    init(userDefaults: UserDefaults = .standard, storageKey: String = "cairn.providerSnapshots.v12") {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
    }

    func load() -> [String: ProviderSnapshot] {
        guard let data = userDefaults.data(forKey: storageKey) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let entries = try decoder.decode(LossyPayload.self, from: data).snapshots
            let readable = entries.compactMapValues(\.snapshot)
            if readable.count < entries.count {
                AppLog.warn(.cache, "cache held \(entries.count - readable.count) unreadable snapshot(s), dropping only those")
            }
            return readable
        } catch {
            AppLog.warn(.cache, "cache decode failed, dropping stored snapshots: \(error.localizedDescription)")
            return [:]
        }
    }

    func save(_ snapshots: [String: ProviderSnapshot]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            userDefaults.set(try encoder.encode(Payload(snapshots: snapshots)), forKey: storageKey)
        } catch {
            AppLog.warn(.cache, "encode failed, snapshot not persisted: \(error.localizedDescription)")
        }
    }
}
