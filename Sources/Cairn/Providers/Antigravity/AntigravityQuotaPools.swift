import Foundation

/// Groups the quota summary's buckets into the four shared rows. Google first sent one pooled bucket
/// per row (`gemini-5h`, `gemini-weekly`, `3p-5h`, `3p-weekly`); since late November 2026 it can send
/// one bucket per model instead (`gemini-3.8-flash-high`, `claude-sonnet-4-6`, `gpt-oss-120b-medium`).
/// A pooled bucket always wins its row. Per-model buckets fill a row the pooled ones left empty, with
/// the most constrained model (lowest remaining fraction) of that pool and window.
enum AntigravityQuotaPools {
    enum Pool: CaseIterable { case gemini, thirdParty }
    enum Window { case session, weekly }

    struct Slot: Hashable {
        let pool: Pool
        let window: Window
    }

    struct Entry: Equatable {
        let fraction: Double
        let resetTime: Date?
    }

    struct Rows {
        /// Rows with a known window, from a pooled bucket or the most constrained per-model bucket.
        var slots: [Slot: Entry] = [:]
        /// Per-model buckets whose window Google did not say, the most constrained per pool. Shown only
        /// for a pool that has no windowed row, under the pool's name and with no period.
        var unwindowed: [Pool: Entry] = [:]
    }

    static let pooledIDs: [String: Slot] = [
        "gemini-5h": Slot(pool: .gemini, window: .session),
        "gemini-weekly": Slot(pool: .gemini, window: .weekly),
        "3p-5h": Slot(pool: .thirdParty, window: .session),
        "3p-weekly": Slot(pool: .thirdParty, window: .weekly)
    ]

    static func rows(_ groups: [QuotaSummaryGroup], logging: Bool) -> Rows {
        var pooled: [Slot: Entry] = [:]
        var perModel: [Slot: Entry] = [:]
        var unwindowed: [Pool: Entry] = [:]
        for group in groups {
            for bucket in group.buckets ?? [] {
                guard let id = bucket.bucketId?.nilIfEmpty else {
                    if logging { AppLog.warn(LogTag.plugin("antigravity"), "quota summary: skipping a bucket with no id") }
                    continue
                }
                if let slot = pooledIDs[id] {
                    guard pooled[slot] == nil else { continue }
                    guard let entry = entry(bucket) else {
                        if logging {
                            AppLog.warn(LogTag.plugin("antigravity"), "quota summary: pooled bucket has no usable remainingFraction; dropping its line")
                        }
                        continue
                    }
                    pooled[slot] = entry
                    continue
                }
                guard bucket.disabled != true, !bucket.hasInvalidDisabledFlag else { continue }
                guard let entry = entry(bucket) else {
                    if logging {
                        AppLog.warn(LogTag.plugin("antigravity"), "quota summary: model bucket has no usable remainingFraction; leaving it out")
                    }
                    continue
                }
                let pool = pool(bucketID: id, groupName: group.displayName)
                if let window = window(bucket.window, bucketID: id) {
                    perModel[Slot(pool: pool, window: window)] = tighter(perModel[Slot(pool: pool, window: window)], entry)
                } else {
                    unwindowed[pool] = tighter(unwindowed[pool], entry)
                }
            }
        }
        var rows = Rows(slots: pooled.merging(perModel) { pooledEntry, _ in pooledEntry })
        for (pool, entry) in unwindowed where !rows.slots.keys.contains(where: { $0.pool == pool }) {
            rows.unwindowed[pool] = entry
        }
        return rows
    }

    /// `gemini-*` ids, or a group Google names Gemini, are the Gemini pool. Every other model (Claude,
    /// GPT-OSS, anything new) shares the third-party pool, as the pooled `3p-*` buckets did.
    static func pool(bucketID: String, groupName: String?) -> Pool {
        let lowered = bucketID.lowercased()
        if lowered.hasPrefix("gemini") { return .gemini }
        if lowered.hasPrefix("claude") || lowered.hasPrefix("gpt") { return .thirdParty }
        if groupName?.lowercased().contains("gemini") == true { return .gemini }
        return .thirdParty
    }

    /// The bucket's own `window`, or a `-5h` / `-weekly` suffix on its id when the field is absent.
    /// Anything else is unknown; a reset time alone is not used to guess, since a weekly window near
    /// its end looks like a 5-hour one.
    static func window(_ raw: String?, bucketID: String) -> Window? {
        if let raw = raw?.nilIfEmpty {
            var key = raw.lowercased().filter { $0.isLetter || $0.isNumber }
            for prefix in ["quotawindow", "window"] where key.hasPrefix(prefix) { key.removeFirst(prefix.count) }
            if ["5h", "5hr", "5hour", "5hours", "fivehour", "fivehours", "session"].contains(key) { return .session }
            if ["weekly", "week", "7d", "7day", "7days", "1w"].contains(key) { return .weekly }
            return nil
        }
        let id = bucketID.lowercased()
        if id.hasSuffix("-5h") { return .session }
        if id.hasSuffix("-weekly") { return .weekly }
        return nil
    }

    /// Describe buckets with fixed categories so response strings cannot enter the log.
    static func shapeDescription(_ groups: [QuotaSummaryGroup]) -> String {
        let described = groups.map { group in
            let buckets = (group.buckets ?? []).map { bucket in
                let id = bucket.bucketId ?? ""
                let kind = if let pooled = pooledIDs[id] {
                    pooled.pool == .gemini ? "gemini-pooled" : "third-party-pooled"
                } else if id.isEmpty {
                    "missing-id"
                } else {
                    pool(bucketID: id, groupName: group.displayName) == .gemini ? "gemini-model" : "third-party-model"
                }
                let period: String = switch pooledIDs[id]?.window ?? window(bucket.window, bucketID: id) {
                case .session: "session"
                case .weekly: "weekly"
                case nil: "unknown"
                }
                return "\(kind)@\(period)\(bucket.disabled == true ? "(disabled)" : "")"
            }
            return "[\(buckets.joined(separator: ","))]"
        }
        return "\(groups.count) groups: " + described.joined(separator: "; ")
    }

    private static func entry(_ bucket: QuotaSummaryBucket) -> Entry? {
        guard let raw = bucket.remainingFraction,
              let fraction = AntigravityUsageMapper.usableRemainingFraction(raw) else { return nil }
        return Entry(fraction: fraction, resetTime: bucket.resetTime.flatMap { CairnISO8601.date(from: $0) }.flatMap(ProviderParse.bounded))
    }

    /// The more constrained of two buckets; on a tie the one that resets later, so the row never
    /// promises relief before the tightest model gets it.
    private static func tighter(_ current: Entry?, _ candidate: Entry) -> Entry {
        guard let current else { return candidate }
        if candidate.fraction != current.fraction { return candidate.fraction < current.fraction ? candidate : current }
        guard let candidateReset = candidate.resetTime else { return current }
        guard let currentReset = current.resetTime else { return candidate }
        return candidateReset > currentReset ? candidate : current
    }
}
