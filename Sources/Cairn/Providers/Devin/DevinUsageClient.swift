import Foundation

struct DevinUsageClient: Sendable {
    static let defaultAPIServerURL = URL(string: "https://server.codeium.com")!
    static let apiServerURLKey = "api_server_url"
    static let cloudCompatVersion = "1.108.2"

    var http: any HTTPClient

    func fetchUserStatus(_ tokens: OAuthTokens) async throws -> HTTPResponse {
        var apiServerURL = Self.defaultAPIServerURL
        if let saved = tokens.extras[Self.apiServerURLKey] {
            if let url = URL(string: saved), DevinLogin.isAllowedServerURL(url) {
                apiServerURL = url
            } else {
                // A sign-in saved before the allowlist: the key goes only to Codeium's own server.
                AppLog.warn(LogTag.plugin("devin"), "saved API server is not a Codeium, Windsurf, or Devin host; reading from \(apiServerURL.host() ?? "")")
            }
        }
        let body: [String: Any] = [
            "metadata": [
                "apiKey": tokens.accessToken,
                "ideName": "devin",
                "ideVersion": Self.cloudCompatVersion,
                "extensionName": "devin",
                "extensionVersion": Self.cloudCompatVersion,
                "locale": "en"
            ]
        ]
        return try await http.send(HTTPRequest(
            method: "POST",
            url: apiServerURL.appending(path: "exa.seat_management_pb.SeatManagementService/GetUserStatus"),
            headers: [
                "Content-Type": "application/json",
                "Connect-Protocol-Version": "1"
            ],
            body: try JSONSerialization.data(withJSONObject: body),
            timeout: 15
        ))
    }
}
