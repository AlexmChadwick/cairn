import Foundation

enum CopilotUsageMapper {
    static let periodMs = MetricPeriod.monthMs

    static func map(_ response: HTTPResponse) throws -> ProviderUsage {
        guard let body = ProviderParse.jsonObject(response.body) else {
            throw ProviderError.invalidResponse
        }
        return try map(body: body)
    }

    static func map(body: [String: Any]) throws -> ProviderUsage {
        AppLog.notice(LogTag.plugin("copilot"), "usage shape: \(shapeDescription(body))")
        let plan = planLabel(body["copilot_plan"])
        let resetsAt = parseResetDate(body["quota_reset_date"])
            ?? parseResetDate(body["limited_user_reset_date"])

        var lines: [MetricLine] = []

        let snapshots = body["quota_snapshots"] as? [String: Any]
        let premium = snapshots?["premium_interactions"]
        let creditsLine = snapshotLine(label: "Credits", premium, resetsAt: resetsAt)
        appendIfPresent(&lines, creditsLine)
        if creditsLine != nil {
            appendIfPresent(&lines, overageLine(premium))
        }

        appendIfPresent(&lines, snapshotLine(label: "Chat", snapshots?["chat"], resetsAt: resetsAt))
        appendIfPresent(&lines, snapshotLine(label: "Completions", snapshots?["completions"], resetsAt: resetsAt))

        if lines.isEmpty {
            let limited = body["limited_user_quotas"] as? [String: Any]
            let monthly = body["monthly_quotas"] as? [String: Any]
            appendIfPresent(&lines, limitedLine(label: "Chat", remaining: limited?["chat"], total: monthly?["chat"], resetsAt: resetsAt))
            appendIfPresent(&lines, limitedLine(label: "Completions", remaining: limited?["completions"], total: monthly?["completions"], resetsAt: resetsAt))
        }

        guard !lines.isEmpty else {
            guard ProviderParse.bool(body["token_based_billing"]) == true else {
                throw ProviderError.unavailable("Copilot usage data is unavailable for this account.")
            }
            return personalCredits(plan: plan, premium, resetsAt: resetsAt)
        }

        return ProviderUsage(plan: plan, lines: lines)
    }

    private static func snapshotLine(label: String, _ raw: Any?, resetsAt: Date?) -> MetricLine? {
        guard let snapshot = raw as? [String: Any] else { return nil }

        let entitlement = ProviderParse.number(snapshot["entitlement"])
        let remaining = ProviderParse.number(snapshot["remaining"])

        // Unlimited: the explicit flag, or GitHub's `-1` sentinel on entitlement/remaining. Suppress.
        if ProviderParse.bool(snapshot["unlimited"]) == true || entitlement == -1 || remaining == -1 {
            return nil
        }
        if entitlement == 0 { return nil }

        let usedPercent: Double
        if let percentRemaining = ProviderParse.number(snapshot["percent_remaining"]) {
            usedPercent = ProviderParse.clampPercent(100 - percentRemaining)
        } else if let entitlement, entitlement > 0, let remaining {
            usedPercent = ProviderParse.clampPercent(100 - (remaining / entitlement) * 100)
        } else {
            return nil
        }

        return .percent(label, usedPercent, resetsAt: resetsAt, periodMs: periodMs)
    }

    /// Token-based billing counts AI credits in `premium_interactions`. With a monthly allowance in
    /// `entitlement` the credits used show as a share of it; with no allowance (a pooled seat, or one
    /// GitHub marks unlimited) only the count used is known, titled so it doesn't read as a balance.
    private static func personalCredits(plan: String?, _ raw: Any?, resetsAt: Date?) -> ProviderUsage {
        guard let snapshot = raw as? [String: Any],
              let creditsUsed = ProviderParse.number(snapshot["credits_used"]),
              creditsUsed > 0
        else {
            return ProviderUsage(plan: plan, lines: [])
        }
        if ProviderParse.bool(snapshot["unlimited"]) != true,
           let allowance = ProviderParse.number(snapshot["entitlement"]), allowance > 0 {
            let used = ProviderParse.clampPercent(creditsUsed / allowance * 100)
            return ProviderUsage(plan: plan, lines: [.percent("Credits", used, resetsAt: resetsAt, periodMs: periodMs)])
        }
        return ProviderUsage(
            plan: plan,
            lines: [.values(label: "Credits", values: [MetricValue(number: creditsUsed, kind: .count)])],
            lineTitles: ["Credits": "Credits Used"]
        )
    }

    /// The response's shape for the log: key names, the billing flag, and the sign of the credit
    /// allowance. No value that names or identifies the account is included.
    static func shapeDescription(_ body: [String: Any]) -> String {
        let snapshots = body["quota_snapshots"] as? [String: Any]
        let premium = snapshots?["premium_interactions"] as? [String: Any]
        let tokenBased = ProviderParse.bool(body["token_based_billing"]).map(String.init) ?? "absent"
        let unlimited = premium.flatMap { ProviderParse.bool($0["unlimited"]) }.map(String.init) ?? "absent"
        let entitlement: String = switch premium.flatMap({ ProviderParse.number($0["entitlement"]) }) {
        case nil: "absent"
        case let value? where value > 0: "positive"
        case let value? where value == 0: "zero"
        default: "negative"
        }
        let topKeys = knownKeys(body, [
            "analytics_tracking_id", "copilot_plan", "limited_user_quotas", "limited_user_reset_date",
            "login", "monthly_quotas", "quota_reset_date", "quota_snapshots", "token_based_billing"
        ])
        let snapshotKeys = knownKeys(snapshots, ["chat", "completions", "premium_interactions"])
        let premiumKeys = knownKeys(premium, [
            "credits_used", "entitlement", "overage_count", "overage_permitted",
            "percent_remaining", "remaining", "unlimited"
        ])
        return "token_based_billing=\(tokenBased) top=[\(topKeys)] quota_snapshots=[\(snapshotKeys)] "
            + "premium_interactions=[\(premiumKeys)] unlimited=\(unlimited) entitlement=\(entitlement)"
    }

    private static func knownKeys(_ object: [String: Any]?, _ names: [String]) -> String {
        guard let object else { return "-" }
        return names.filter { object[$0] != nil }.joined(separator: ",")
    }

    private static func overageLine(_ raw: Any?) -> MetricLine? {
        guard let snapshot = raw as? [String: Any],
              ProviderParse.bool(snapshot["overage_permitted"]) == true
        else {
            return nil
        }
        let overage = max(0, ProviderParse.number(snapshot["overage_count"]) ?? 0)
        return .values(label: "Extra Usage", values: [MetricValue(number: overage, kind: .count)])
    }

    private static func limitedLine(label: String, remaining: Any?, total: Any?, resetsAt: Date?) -> MetricLine? {
        guard let total = ProviderParse.number(total), total > 0,
              let remaining = ProviderParse.number(remaining)
        else {
            return nil
        }
        let used = max(0, total - remaining)
        return .percent(label, ProviderParse.clampPercent((used / total) * 100), resetsAt: resetsAt, periodMs: periodMs)
    }

    private static func appendIfPresent(_ lines: inout [MetricLine], _ line: MetricLine?) {
        if let line { lines.append(line) }
    }

    private static func planLabel(_ value: Any?) -> String? {
        guard let raw = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw.titleCased(separator: { $0 == "_" || $0 == " " || $0 == "-" }, lowercasingTail: true)
    }

    private static func parseResetDate(_ value: Any?) -> Date? {
        guard let raw = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let date = CairnISO8601.date(from: raw) { return ProviderParse.bounded(date) }
        // GitHub sends `yyyy-MM-dd`. A lenient day formatter would roll 2026-02-31 into March.
        return CairnISO8601.utcDay(from: raw).flatMap(ProviderParse.bounded)
    }
}
