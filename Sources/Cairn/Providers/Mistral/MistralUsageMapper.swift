import Foundation

/// Maps the Admin API's three reads into card rows. The usage response carries the month's cost and
/// per-category consumption (chat, completion, ocr, audio, connectors, libraries_api, fine_tuning,
/// vibe_usage); the spend limit carries the organization's cap; the rate limit carries the
/// organization's requests-per-second ceiling, a cap with no consumption to measure, so it becomes a
/// badge rather than a meter.
enum MistralUsageMapper {
    static let spendLabel = "Monthly Spend"
    static let rateLimitLabel = "Rate Limit"
    static let vibePlanLabel = "Vibe plan"

    static func mapPersonal(
        subscriptionResponse: HTTPResponse,
        budgetResponse: HTTPResponse
    ) throws -> ProviderUsage {
        if subscriptionResponse.statusCode == 401 || budgetResponse.statusCode == 401 {
            throw ProviderError.keyRejected("Mistral rejected the API key.")
        }
        let subscriptionRead = (200..<300).contains(subscriptionResponse.statusCode)
        if !subscriptionRead && ![403, 404].contains(subscriptionResponse.statusCode) {
            throw ProviderError.failed(subscriptionResponse)
        }
        let subscription = subscriptionRead ? ProviderParse.jsonObject(subscriptionResponse.body) : nil
        let plan = (subscription?["plan_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

        let statuses = [subscriptionResponse.statusCode, budgetResponse.statusCode]
        if statuses.contains(403) {
            return ProviderUsage(plan: plan, lines: [], notice: "This API key does not have permission to view Vibe usage.")
        } else if statuses.contains(404) {
            return ProviderUsage(plan: plan, lines: [], notice: "Mistral reported no Vibe budget for this account.")
        } else if !(200..<300).contains(budgetResponse.statusCode) {
            throw ProviderError.failed(budgetResponse)
        }

        let budgetObj = ProviderParse.jsonObject(budgetResponse.body)
        guard let vibeBudget = budgetObj?["vibe_budget"] as? [String: Any],
              let rawPercent = ProviderParse.number(vibeBudget["usage_percentage"])
        else {
            return ProviderUsage(plan: plan, lines: [], notice: "No Vibe budget reported for this account.")
        }

        let percent = ProviderParse.clampPercent(rawPercent)
        let resetsAt = parseResetDate(vibeBudget["reset_at"])
        let line = MetricLine.percent(vibePlanLabel, percent, resetsAt: resetsAt)
        return ProviderUsage(plan: plan, lines: [line])
    }

    private static func parseResetDate(_ value: Any?) -> Date? {
        if let string = value as? String, let date = CairnISO8601.date(from: string) { return date }
        if let number = ProviderParse.number(value) {
            return ProviderParse.date(epochSeconds: number > 1e11 ? number / 1000 : number)
        }
        return nil
    }

    static func map(usageBody: Data, spendLimitBody: Data?, rateLimitBody: Data?) throws -> ProviderUsage {
        guard let usage = ProviderParse.jsonObject(usageBody), let spend = totalCost(in: usage) else {
            throw ProviderError.invalidResponse
        }
        let currency = (usage["currency"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "USD"
        var lines = [spendLine(spend: spend, limit: spendLimitBody.flatMap(spendLimit(in:)), currency: currency)]
        if let requestsPerSecond = rateLimitBody.flatMap(requestsPerSecond(in:)) {
            lines.append(.badge(label: rateLimitLabel, text: requestRateText(requestsPerSecond)))
        }
        return ProviderUsage(plan: nil, lines: lines)
    }

    /// The month's cost: the reported total when the response carries one, else the sum of the
    /// per-category costs. A month with no usage reports a plain zero.
    private static func totalCost(in usage: [String: Any]) -> Double? {
        if let total = ProviderParse.number(usage["total_cost"]) { return max(0, total) }
        guard let consumption = usage["consumption"] as? [String: Any] else { return nil }
        var total = 0.0
        for (_, value) in consumption {
            guard let category = value as? [String: Any] else { return nil }
            total += max(0, ProviderParse.number(category["cost"]) ?? 0)
        }
        // Finite costs can still add up to infinity, which would reach the card as the month's spend.
        return total.isFinite ? total : nil
    }

    /// The organization's spend limit, when it has one. It is a secondary read, so a body that
    /// fails to parse leaves the spend without its bar rather than failing the whole card.
    private static func spendLimit(in body: Data) -> Double? {
        guard let limit = ProviderParse.jsonObject(body)?["spend_limit"] as? [String: Any] else { return nil }
        return ProviderParse.number(limit["amount"])
    }

    /// The per-model token limits the rate-limit response also carries are caps without usage
    /// figures, one row per model, and are not mapped.
    private static func requestsPerSecond(in body: Data) -> Double? {
        ProviderParse.number(ProviderParse.jsonObject(body)?["requests_per_second"]).flatMap { $0 >= 0 ? $0 : nil }
    }

    private static func spendLine(spend: Double, limit: Double?, currency: String) -> MetricLine {
        if let limit, limit > 0 {
            return .progress(
                label: spendLabel,
                used: spend,
                limit: limit,
                format: .currency(code: currency),
                periodDurationMs: MetricPeriod.monthMs
            )
        }
        return .values(label: spendLabel, values: [MetricValue(number: spend, kind: .dollars, currencyCode: currency)])
    }

    private static func requestRateText(_ requestsPerSecond: Double) -> String {
        // `Int(_:)` traps out of range, so a whole rate prints through the checked conversion.
        let whole = requestsPerSecond == requestsPerSecond.rounded() ? ProviderParse.int(requestsPerSecond) : nil
        let rate = whole.map { String($0) } ?? String(requestsPerSecond)
        return "\(rate) req/s"
    }
}
