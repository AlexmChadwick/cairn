import Foundation

/// Kiro's `GetUsageLimits`, the call the Kiro IDE and kiro-cli make for `/usage`. Amazon does not document
/// it; this is the AWS JSON form open-source usage trackers send. See docs/providers/kiro.md.
struct KiroUsageClient: Sendable {
    /// The usage hosts by the region a profile ARN names. Any other region is refused, so a token is never
    /// sent to a host this list doesn't know.
    static let endpoints: [String: URL] = [
        "us-east-1": URL(string: "https://codewhisperer.us-east-1.amazonaws.com/")!,
        "eu-central-1": URL(string: "https://q.eu-central-1.amazonaws.com/")!
    ]
    static let target = "AmazonCodeWhispererService.GetUsageLimits"

    var http: any HTTPClient

    func fetchUsageLimits(accessToken: String, profileARN: String?, identityProvider: KiroSignIn?) async throws -> HTTPResponse {
        guard let url = Self.endpoint(profileARN: profileARN) else {
            AppLog.warn(LogTag.auth("kiro"), "the sign-in's profile names a region Cairn has no usage host for")
            throw ProviderError.unavailable("Kiro signed this account in to a region Cairn can’t read usage from yet.")
        }
        var body: [String: String] = [:]
        body["profileArn"] = profileARN
        var headers = [
            "Authorization": "Bearer \(accessToken)",
            "Content-Type": "application/x-amz-json-1.0",
            "Accept": "application/json",
            "X-Amz-Target": Self.target,
            "User-Agent": "Cairn"
        ]
        headers["X-Kiro-Idp"] = identityProvider?.rawValue
        return try await http.send(HTTPRequest(
            method: "POST",
            url: url,
            headers: headers,
            body: try JSONSerialization.data(withJSONObject: body),
            timeout: 15,
            isSignInRedirect: KiroLogin.stopsRedirect(from: url)
        ))
    }

    /// A Builder ID sign-in may carry no profile, which reads at us-east-1. A profile is
    /// `arn:aws:codewhisperer:<region>:<account>:profile/<id>`; a malformed one reads nowhere.
    static func endpoint(profileARN: String?) -> URL? {
        guard let profileARN else { return endpoints["us-east-1"] }
        let parts = profileARN.split(separator: ":", maxSplits: 5, omittingEmptySubsequences: false)
        guard parts.count == 6, parts[0] == "arn", parts[1] == "aws", parts[2] == "codewhisperer",
              parts[5].hasPrefix("profile/"), parts[5].count > "profile/".count,
              profileARN.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
        else { return nil }
        return endpoints[String(parts[3])]
    }

    /// Kiro refuses an expired or revoked token with 401, or with 403 or 400 naming the bearer token or
    /// an access denial. A 403 that names a reason (an unsupported feature, a suspension) is not the token.
    static func isTokenRefusal(_ response: HTTPResponse) -> Bool {
        if response.statusCode == 401 { return true }
        guard [400, 403].contains(response.statusCode) else { return false }
        guard KiroUsageMapper.refusalReason(response.body) == nil else { return false }
        let json = ProviderParse.jsonObject(response.body)
        let type = (json?["__type"] as? String) ?? response.header("x-amzn-errortype") ?? ""
        let message = ((json?["message"] as? String) ?? (json?["Message"] as? String) ?? "").lowercased()
        return type.contains("AccessDeniedException") || type.contains("ExpiredTokenException")
            || type.contains("UnauthorizedException") || message.contains("bearer token")
            || (response.statusCode == 403 && json?["reason"] == nil)
    }
}
