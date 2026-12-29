import Foundation

/// Read-only calls into Mistral's Admin API, whose usage-metrics page documents the `x-api-key`
/// header (the generated API reference also shows `Authorization: Bearer`; this client sends the
/// documented header). Never POST: the spend-limit endpoints change the organization's cap.
struct MistralUsageClient: Sendable {
    static let baseURL = URL(string: "https://api.mistral.ai/v1/admin")!
    static let usageURL = baseURL.appending(path: "usage")
    static let spendLimitURL = baseURL.appending(path: "spend-limit")
    static let rateLimitURL = baseURL.appending(path: "rate-limit")

    static let subscriptionURL = URL(string: "https://api.mistral.ai/v1/billing/subscription")!
    static let budgetURL = URL(string: "https://api.mistral.ai/v1/billing/budget")!

    var http: any HTTPClient

    /// The running month the Admin API bills, as UTC month and year: the endpoints take calendar
    /// month numbers, and the running month is the one the page shows by default.
    static func billingPeriod(of date: Date) -> (month: Int, year: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let components = calendar.dateComponents([.month, .year], from: date)
        return (components.month ?? 1, components.year ?? 2000)
    }

    func fetchUsage(apiKey: String, now: Date) async throws -> HTTPResponse {
        let period = Self.billingPeriod(of: now)
        var components = URLComponents(url: Self.usageURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "month", value: String(period.month)),
            URLQueryItem(name: "year", value: String(period.year))
        ]
        return try await get(components.url!, apiKey: apiKey)
    }

    func fetchSpendLimit(apiKey: String) async throws -> HTTPResponse {
        try await get(Self.spendLimitURL, apiKey: apiKey)
    }

    func fetchRateLimit(apiKey: String) async throws -> HTTPResponse {
        try await get(Self.rateLimitURL, apiKey: apiKey)
    }

    func fetchSubscription(apiKey: String) async throws -> HTTPResponse {
        try await getBearer(Self.subscriptionURL, apiKey: apiKey)
    }

    func fetchBudget(apiKey: String) async throws -> HTTPResponse {
        try await getBearer(Self.budgetURL, apiKey: apiKey)
    }

    private func getBearer(_ url: URL, apiKey: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "Authorization": "Bearer \(apiKey)",
                "Accept": "application/json"
            ],
            timeout: 15
        ))
    }

    private func get(_ url: URL, apiKey: String) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "x-api-key": apiKey,
                "Accept": "application/json"
            ],
            timeout: 15
        ))
    }
}
