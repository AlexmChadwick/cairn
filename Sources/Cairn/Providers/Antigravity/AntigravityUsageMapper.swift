import Foundation

enum AntigravityUsageMapper {
    static let summaryBuckets: [(bucketID: String, label: String, periodMs: Int)] = [
        ("gemini-5h", AntigravityMetric.sessionLabel, MetricPeriod.sessionMs),
        ("gemini-weekly", AntigravityMetric.weeklyLabel, MetricPeriod.weekMs),
        ("3p-5h", AntigravityMetric.claudeLabel, MetricPeriod.sessionMs),
        ("3p-weekly", AntigravityMetric.claudeWeeklyLabel, MetricPeriod.weekMs)
    ]

    static func parseQuotaSummaries(_ bodies: [Data]) -> [MetricLine]? {
        let groupLists = bodies.compactMap { data -> [QuotaSummaryGroup]? in
            guard let groups = summaryGroups(data) else {
                AppLog.warn(LogTag.plugin("antigravity"), "quota summary response has no decodable groups; treating as not-a-summary")
                return nil
            }
            return groups
        }
        guard !groupLists.isEmpty else { return nil }
        for groups in groupLists {
            AppLog.notice(LogTag.plugin("antigravity"), "quota summary shape: \(AntigravityQuotaPools.shapeDescription(groups))")
        }

        let rows = AntigravityQuotaPools.rows(sharedGroups(groupLists.joined()), logging: true)
        var lines: [MetricLine] = summaryBuckets.compactMap { spec in
            guard let slot = AntigravityQuotaPools.pooledIDs[spec.bucketID] else { return nil }
            if let entry = rows.slots[slot] {
                return line(pool: spec.label, fraction: entry.fraction, resetTime: entry.resetTime, periodMs: spec.periodMs)
            }
            // A pool whose models carry no window shows on its weekly row, which is titled by the pool
            // alone ("Gemini", "Claude"), with no period so no pace is drawn against a guessed one.
            guard slot.window == .weekly, let entry = rows.unwindowed[slot.pool] else { return nil }
            return line(pool: spec.label, fraction: entry.fraction, resetTime: entry.resetTime, periodMs: nil)
        }
        if let argon = groupLists.lazy.compactMap(argonWeeklyLine).first {
            let index = lines.firstIndex {
                $0.label == AntigravityMetric.claudeLabel || $0.label == AntigravityMetric.claudeWeeklyLabel
            } ?? lines.endIndex
            lines.insert(argon, at: index)
        }
        return lines
    }

    private static func sharedGroups<S: Sequence>(_ groups: S) -> [QuotaSummaryGroup] where S.Element == QuotaSummaryGroup {
        groups.filter { $0.displayName != argonGroupName }
    }

    private static let argonGroupName = "Gemini 4 Argon"

    private static func argonWeeklyLine(_ groups: [QuotaSummaryGroup]) -> MetricLine? {
        let argonGroups = groups.filter { $0.displayName == argonGroupName }
        guard !argonGroups.isEmpty else { return nil }
        let buckets = argonGroups.flatMap { $0.buckets ?? [] }
        for bucket in buckets where bucket.window != "weekly" {
            AppLog.warn(LogTag.plugin("antigravity"), unsupportedArgonWindowWarning(bucket.window))
        }
        let weekly = buckets.filter { $0.window == "weekly" }
        guard weekly.count == 1, let bucket = weekly.first,
              let id = bucket.bucketId?.nilIfEmpty,
              !summaryBuckets.contains(where: { $0.bucketID == id }) else {
            AppLog.warn(LogTag.plugin("antigravity"), "Argon quota group has no unambiguous separate weekly bucket; dropping its line")
            return nil
        }
        guard !bucket.hasInvalidDisabledFlag else {
            AppLog.warn(LogTag.plugin("antigravity"), "Argon weekly quota has an unusable disabled flag; dropping its line")
            return nil
        }
        guard bucket.disabled != true else { return nil }
        guard let raw = bucket.remainingFraction, let fraction = usableRemainingFraction(raw) else {
            AppLog.warn(LogTag.plugin("antigravity"), "Argon weekly quota has no usable remainingFraction; dropping its line")
            return nil
        }
        return line(
            pool: AntigravityMetric.argonWeeklyLabel,
            fraction: fraction,
            resetTime: bucket.resetTime.flatMap { CairnISO8601.date(from: $0) }.flatMap(ProviderParse.bounded),
            periodMs: MetricPeriod.weekMs
        )
    }

    static func unsupportedArgonWindowWarning(_ window: String?) -> String {
        let category: String = switch AntigravityQuotaPools.window(window, bucketID: "") {
        case .weekly: "weekly"
        case .session: "session"
        case nil: window == nil ? "absent" : "other"
        }
        return "Argon quota has unsupported window (category: \(category)); skipping its bucket"
    }

    /// Whether one response fills all four shared rows with a windowed quota, from pooled or per-model
    /// buckets.
    static func isCompleteSummary(_ data: Data) -> Bool {
        guard let groups = summaryGroups(data) else { return false }
        let slots = AntigravityQuotaPools.rows(sharedGroups(groups), logging: false).slots
        return AntigravityQuotaPools.pooledIDs.values.allSatisfy { slots[$0] != nil }
    }

    private static func summaryGroups(_ data: Data) -> [QuotaSummaryGroup]? {
        guard let envelope = try? JSONDecoder().decode(QuotaSummaryEnvelope.self, from: data) else { return nil }
        return envelope.response?.groups ?? envelope.groups
    }

    static let paidTierPlans = ["g1-pro-tier": "Google AI Pro", "g1-ultra-tier": "Google AI Ultra", "g1-ultra-lite-tier": "Google AI Ultra Lite"]

    static func parseLoadCodeAssistPlan(_ data: Data) -> String? {
        guard let envelope = try? JSONDecoder().decode(CCLoadEnvelope.self, from: data) else { return nil }
        if let id = envelope.paidTier?.id, let plan = paidTierPlans[id] { return plan }
        return formatPlan(envelope.paidTier?.name ?? envelope.currentTier?.name)
    }

    static func parseProject(_ data: Data) -> String? {
        (try? JSONDecoder().decode(CCLoadEnvelope.self, from: data))?.cloudaicompanionProject?.nilIfEmpty
    }

    /// A share of the allowance left. Values from -1 to 0 still mean the pool is used up. Anything
    /// below -1, or above 1 aside from a rounding hair, is not a fraction and must not be clamped
    /// into 0% or 100% used.
    static func usableRemainingFraction(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        if value < 0 { return value >= -1 ? 0 : nil }
        if value > 1 { return value <= 1.001 ? 1 : nil }
        return value
    }

    static func line(pool: String, fraction: Double, resetTime: Date?, periodMs: Int?) -> MetricLine {
        let clamped = max(0, min(1, fraction))
        let used = ((1 - clamped) * 100).rounded()
        return .percent(pool, used, resetsAt: resetTime, periodMs: periodMs)
    }

    static func formatPlan(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return nil }
        for tier in ["Ultra Lite", "Ultra", "Pro"] where trimmed.lowercased().contains(tier.lowercased()) {
            return "Google AI \(tier)"
        }
        return trimmed.titleCased(separator: \.isWhitespace)
    }
}

private struct QuotaSummaryEnvelope: Decodable {
    let response: QuotaSummaryRoot?
    let groups: [QuotaSummaryGroup]?
}

private struct QuotaSummaryRoot: Decodable {
    let groups: [QuotaSummaryGroup]?
}

struct QuotaSummaryGroup: Decodable {
    let displayName: String?
    let buckets: [QuotaSummaryBucket]?

    private enum CodingKeys: String, CodingKey { case displayName, buckets }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayName = (try? container.decodeIfPresent(String.self, forKey: .displayName)) ?? nil
        buckets = try container.decodeIfPresent([QuotaSummaryBucket].self, forKey: .buckets)
    }
}

struct QuotaSummaryBucket: Decodable {
    let bucketId: String?
    let remainingFraction: Double?
    let resetTime: String?
    let window: String?
    let disabled: Bool?
    let hasInvalidDisabledFlag: Bool

    private enum CodingKeys: String, CodingKey { case bucketId, remainingFraction, resetTime, window, disabled }

    init(from decoder: Decoder) {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        bucketId = container.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .bucketId)) ?? nil }
        remainingFraction = container.flatMap { (try? $0.decodeIfPresent(Double.self, forKey: .remainingFraction)) ?? nil }
        resetTime = container.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .resetTime)) ?? nil }
        window = container.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .window)) ?? nil }
        do {
            disabled = try container?.decodeIfPresent(Bool.self, forKey: .disabled)
            hasInvalidDisabledFlag = false
        } catch {
            disabled = nil
            hasInvalidDisabledFlag = true
        }
    }
}

private struct CCLoadEnvelope: Decodable {
    let cloudaicompanionProject: String?
    let currentTier: Tier?
    let paidTier: Tier?

    struct Tier: Decodable {
        let id: String?
        let name: String?
    }
}
