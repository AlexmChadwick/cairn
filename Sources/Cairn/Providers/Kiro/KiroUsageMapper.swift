import Foundation

/// Maps Kiro's `GetUsageLimits` answer. Kiro meters one resource, `CREDIT`: the plan's monthly credits,
/// then bonus and trial credits, then overage while the account has it on. `currentUsage` already counts
/// the overage, so the plan's share is the usage less the overage.
enum KiroUsageMapper {
    static let creditsLabel = "Credits"
    static let bonusLabel = "Bonus Credits"
    static let extraLabel = "Extra Usage"
    static let periodMs = MetricPeriod.monthMs

    static func map(_ body: Data) throws -> ProviderUsage {
        guard let json = ProviderParse.jsonObject(body),
              let breakdowns = json["usageBreakdownList"] as? [[String: Any]]
        else { throw ProviderError.invalidResponse }
        let credits = breakdowns.filter { ($0["resourceType"] as? String)?.uppercased() == "CREDIT" }
        guard credits.count <= 1 else { throw ProviderError.invalidResponse }
        guard let credit = credits.first else {
            throw ProviderError.unavailable("Kiro reports no credits for this account.")
        }

        let rawLimit = try amount(credit, "usageLimit")
        let rawUsed = try amount(credit, "currentUsage")
        let overage = try amount(credit, "currentOverages") ?? 0
        guard let limit = rawLimit, let used = rawUsed, used >= overage else { throw ProviderError.invalidResponse }
        let resetsAt = date(credit["nextDateReset"]) ?? date(json["nextDateReset"])

        var lines: [MetricLine] = []
        let bonus = try bonusCredits(credit)
        if limit > 0 {
            // With bonus or trial credits, Kiro may count their spend in `currentUsage`, past the plan's own
            // limit; the plan is then used up and the rest shows on Bonus Credits.
            let planUsed = bonus == nil ? used - overage : min(used - overage, limit)
            lines.append(.progress(
                label: creditsLabel, used: planUsed, limit: limit,
                format: .count(suffix: "credits"), resetsAt: resetsAt, periodDurationMs: periodMs
            ))
        }
        if let bonus {
            lines.append(.progress(label: bonusLabel, used: bonus.used, limit: bonus.limit, format: .count(suffix: "credits")))
        }
        if let extra = try extraUsage(json, credit, overage: overage, resetsAt: resetsAt) {
            lines.append(extra)
        }
        guard !lines.isEmpty else {
            throw ProviderError.unavailable("Kiro reports no credits for this account.")
        }
        return ProviderUsage(plan: planName(json["subscriptionInfo"] as? [String: Any]), lines: lines)
    }

    /// The account's email and user id, which name the account when it is added.
    static func userInfo(_ body: Data) -> (email: String?, userID: String?)? {
        guard let info = ProviderParse.jsonObject(body)?["userInfo"] as? [String: Any] else { return nil }
        let email = (info["email"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let userID = (info["userId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        guard email != nil || userID != nil else { return nil }
        return (email: email, userID: userID)
    }

    /// The `reason` Kiro puts on a refusal that is about the account, not the token.
    static func refusalReason(_ body: Data) -> String? {
        guard let reason = ProviderParse.jsonObject(body)?["reason"] as? String, !reason.isEmpty else { return nil }
        return reason
    }

    /// The friendly message for a refusal that names a reason, or nil when the reason is unknown.
    static func refusalMessage(reason: String) -> String? {
        switch reason.uppercased().replacingOccurrences(of: "_", with: "") {
        case "FEATURENOTSUPPORTED": "Kiro doesn’t share usage for this account."
        case "TEMPORARILYSUSPENDED": "Kiro has suspended this account. Check your account at app.kiro.dev."
        default: nil
        }
    }

    /// `KIRO PRO+` is shown as `Pro+`: the card already says Kiro.
    static func planName(_ subscription: [String: Any]?) -> String? {
        guard let raw = (subscription?["subscriptionTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }
        var words = raw.split(separator: " ").map(String.init)
        if words.count > 1, words[0].uppercased() == "KIRO" { words.removeFirst() }
        return words.joined(separator: " ").titleCased(separator: { $0 == " " }, lowercasingTail: true)
    }

    /// Active free-trial and bonus credits, summed. Expired ones count for nothing. A grant field that is
    /// present but negative or unreadable, a `bonuses` that is not a list of objects, a `freeTrialInfo` that is
    /// not an object, or a sum that overflows, is a changed answer and throws.
    private static func bonusCredits(_ credit: [String: Any]) throws -> (used: Double, limit: Double)? {
        var grants: [[String: Any]] = []
        if let raw = credit["bonuses"], !(raw is NSNull) {
            guard let list = raw as? [[String: Any]] else { throw ProviderError.invalidResponse }
            grants = list
        }
        if let raw = credit["freeTrialInfo"], !(raw is NSNull) {
            guard let trial = raw as? [String: Any] else { throw ProviderError.invalidResponse }
            grants.append(trial)
        }
        var used = 0.0
        var limit = 0.0
        for grant in grants {
            let status = ((grant["status"] ?? grant["freeTrialStatus"]) as? String)?.uppercased()
            guard status == nil || status == "ACTIVE" else { continue }
            guard let grantLimit = try amount(grant, "usageLimit"), grantLimit > 0 else { continue }
            let grantUsed = try amount(grant, "currentUsage") ?? 0
            limit += grantLimit
            used += min(grantUsed, grantLimit)
            guard limit.isFinite, used.isFinite else { throw ProviderError.invalidResponse }
        }
        return limit > 0 ? (used, limit) : nil
    }

    /// Overage shows while Kiro reports it on: against its cap when there is one, as a count when not.
    private static func extraUsage(_ json: [String: Any], _ credit: [String: Any], overage: Double, resetsAt: Date?) throws -> MetricLine? {
        let status = ((json["overageConfiguration"] as? [String: Any])?["overageStatus"] as? String)?.uppercased()
        guard status == "ENABLED" else { return nil }
        if let cap = try amount(credit, "overageCap"), cap > 0 {
            return .progress(
                label: extraLabel, used: overage, limit: cap,
                format: .count(suffix: "credits"), resetsAt: resetsAt, periodDurationMs: periodMs
            )
        }
        return .values(label: extraLabel, values: [MetricValue(number: overage, kind: .count, label: "credits")])
    }

    /// The fractional `<key>WithPrecision` when Kiro sends it, else the whole `<key>`. A value present but
    /// negative, non-finite or unreadable is a changed answer, not a zero.
    /// A JSON null counts as absent, the same as a missing field. Any other value must be a finite number of
    /// zero or more, or the answer has changed shape.
    private static func amount(_ object: [String: Any], _ key: String) throws -> Double? {
        let candidates = [object["\(key)WithPrecision"], object[key]].compactMap { $0 }.filter { !($0 is NSNull) }
        guard let raw = candidates.first else { return nil }
        guard let value = ProviderParse.number(raw), value.isFinite, value >= 0 else { throw ProviderError.invalidResponse }
        return value
    }

    /// Kiro sends dates as epoch seconds, often as `1.7882208E9`, and sometimes as ISO 8601 text.
    private static func date(_ value: Any?) -> Date? {
        if let string = value as? String, let date = CairnISO8601.date(from: string) { return date }
        guard let seconds = ProviderParse.number(value), seconds > 0 else { return nil }
        return ProviderParse.date(epochSeconds: seconds > 100_000_000_000 ? seconds / 1_000 : seconds)
    }
}
