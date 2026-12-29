import Foundation

enum GrokUsageMapper {
    static func mapCreditsConfig(_ response: HTTPResponse) throws -> ProviderUsage {
        if response.statusCode == 412,
           (ProviderParse.jsonObject(response.body)?["error"] as? String)?.localizedCaseInsensitiveContains("no personal team") == true {
            return ProviderUsage(lines: [], notice: "Grok team accounts have no personal quota.")
        }
        try ProviderError.requireSuccess(response, kind: .grok)
        let config = try GrokCreditsConfigDecoder.decode(responseBody: response.body)

        var lines: [MetricLine] = []
        // Any period type carries a usage percent, so a monthly or daily period shows it under its own
        // name rather than vanishing when Grok moves off the weekly period.
        let used = ProviderParse.clampPercent(config.usedPercent)
        lines.append(.percent(
            periodLabel(config.periodType), used, resetsAt: config.periodEnd, periodMs: config.periodDurationMs
        ))
        if config.onDemandCap > 0 {
            lines.append(.badge(label: "Pay as you go", text: "\(MetricFormatter.number(config.onDemandCap, kind: .count, style: .row)) cap"))
        }
        return ProviderUsage(lines: lines)
    }

    static func planName(from response: HTTPResponse) -> String? {
        guard (200..<300).contains(response.statusCode),
              let body = ProviderParse.jsonObject(response.body),
              let plan = body["subscription_tier_display"] as? String
        else {
            return nil
        }
        let trimmed = plan.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `USAGE_PERIOD_TYPE_WEEKLY` is "Weekly limit". A type without the usual prefix is "Usage limit".
    private static func periodLabel(_ periodType: String) -> String {
        let prefix = "USAGE_PERIOD_TYPE_"
        guard periodType.hasPrefix(prefix) else { return "Usage limit" }
        let name = periodType.dropFirst(prefix.count).lowercased()
        return name.isEmpty ? "Usage limit" : name.prefix(1).uppercased() + name.dropFirst() + " limit"
    }
}
