import Foundation

extension AntigravityLogin {
    static func refresh(_ refreshToken: String, http: any HTTPClient, now: Date) async throws -> OAuthGrant {
        let form = [
            "client_id=\(clientID.urlFormEncoded)",
            "client_secret=\(clientSecret.urlFormEncoded)",
            "refresh_token=\(refreshToken.urlFormEncoded)",
            "grant_type=refresh_token"
        ].joined(separator: "&")
        let request = HTTPRequest(
            method: "POST",
            url: tokenURL,
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            body: Data(form.utf8),
            timeout: 15
        )
        let token = try await OAuthTokenResponse(renewal: http.send(request), kind: .antigravity)
        return OAuthGrant(accessToken: token.accessToken, expiresAt: now.addingTimeInterval(token.expiresIn ?? 3600))
    }
}

struct AntigravityUsageClient: Sendable {
    static let unavailableMessage = "Antigravity usage is temporarily unavailable. Try again shortly."
    static let cloudCodeBaseURL = "https://cloudcode-pa.googleapis.com"
    static let loadCodeAssistPath = "/v1internal:loadCodeAssist"
    static let quotaSummaryPath = "/v1internal:retrieveUserQuotaSummary"

    var http: HTTPClient

    /// The quota read answered 401: the access token was refused, so a renewed sign-in may read it.
    struct TokenRefused: Error {}

    /// `loadCodeAssist` with Antigravity's client metadata. Without it the response carries only
    /// `allowedTiers` (no `currentTier`/`paidTier`), so the plan can't be read.
    func loadCodeAssist(token: String) async throws -> Data {
        guard let url = URL(string: Self.cloudCodeBaseURL + Self.loadCodeAssistPath) else {
            throw ProviderError.unavailable(Self.unavailableMessage)
        }
        let request = Self.cloudCodeRequest(url: url, token: token, payload: Self.loadCodeAssistPayload)
        guard let response = try? await http.send(request) else {
            throw ProviderError.unavailable(Self.unavailableMessage)
        }
        if ProviderError.isAuthFailure(response) { throw ProviderError.signInExpired(.antigravity) }
        if (200..<300).contains(response.statusCode) { return response.body }
        throw ProviderError.unavailable(Self.unavailableMessage)
    }

    /// The Antigravity client's own User-Agent shape (`%s/%s (aidev_client; os_type=…; arch=…)` in its
    /// language server). Google marks other callers `UNSUPPORTED_CLIENT` and drops `paidTier`.
    static let clientUserAgent: String = {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "amd64"
        #endif
        return "antigravity/2.24.0 (aidev_client; os_type=darwin; arch=\(arch))"
    }()

    static let loadCodeAssistPayload = Data(
        #"{"metadata":{"ideType":"ANTIGRAVITY","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}"#.utf8
    )

    func quotaSummary(token: String, project: String?) async throws -> [Data] {
        let body = project.map { ["project": $0] } ?? [:]
        let payload = (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        guard let url = URL(string: Self.cloudCodeBaseURL + Self.quotaSummaryPath) else {
            throw ProviderError.unavailable(Self.unavailableMessage)
        }
        let request = Self.cloudCodeRequest(url: url, token: token, payload: payload)
        let response = try await http.send(request)
        if (200..<300).contains(response.statusCode) { return [response.body] }
        if response.statusCode == 401 { throw TokenRefused() }
        if Self.requiresSubscription(response) {
            let message = project == nil
                ? "Antigravity couldn’t find a project with quota access for this account. Try again shortly."
                : "Google reports no Antigravity quota subscription for this project."
            throw ProviderError.unavailable(message)
        }
        if ProviderError.isAuthFailure(response) { throw ProviderError.signInExpired(.antigravity) }
        if response.statusCode == 429 { throw ProviderError.failed(response) }
        throw ProviderError.unavailable(Self.unavailableMessage)
    }

    private static func requiresSubscription(_ response: HTTPResponse) -> Bool {
        guard response.statusCode == 403,
              let error = ProviderParse.jsonObject(response.body)?["error"] as? [String: Any],
              let details = error["details"] as? [[String: Any]] else { return false }
        return details.contains { $0["reason"] as? String == "SUBSCRIPTION_REQUIRED" }
    }

    private static func cloudCodeRequest(url: URL, token: String, payload: Data) -> HTTPRequest {
        HTTPRequest(
            method: "POST",
            url: url,
            headers: [
                "Accept": "application/json",
                "Content-Type": "application/json",
                "Authorization": "Bearer \(token)",
                "User-Agent": clientUserAgent
            ],
            body: payload,
            timeout: 15
        )
    }
}
