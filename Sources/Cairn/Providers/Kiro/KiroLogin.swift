import Foundation

/// The ways Kiro signs in that work with a device code, so the sign-in needs no callback port. IAM
/// Identity Center needs an organization's start URL and region, and is not offered yet.
enum KiroSignIn: String, CaseIterable, Hashable, Sendable {
    case google = "Google"
    case github = "Github"
    case builderID = "BuilderId"

    var title: String {
        switch self {
        case .google: "Sign In with Google"
        case .github: "Sign In with GitHub"
        case .builderID: "Sign In with AWS Builder ID"
        }
    }
}

/// Kiro's own sign-in, run inside Cairn: Google and GitHub through Kiro's sign-in service, AWS Builder ID
/// through AWS's documented SSO-OIDC device authorization. Cairn never reads kiro-cli's or the Kiro
/// IDE's token files. The tokens land in Cairn's Keychain with what their renewal needs.
struct KiroLogin: ProviderLogin {
    static let authServiceURL = URL(string: "https://prod.us-east-1.auth.desktop.kiro.dev")!
    static let oidcURL = URL(string: "https://oidc.us-east-1.amazonaws.com")!
    static let builderIDStartURL = "https://view.awsapps.com/start"
    /// The client name kiro-cli uses for its social device sign-in.
    static let socialClientID = "Kiro-CLI"
    static let clientName = "Cairn"
    /// Only the scope `GetUsageLimits` is expected to need; kiro-cli also asks for completions and
    /// conversations, which Cairn never uses. Whether the read works with this one alone is unconfirmed.
    static let scopes = ["codewhisperer:analysis"]
    static let identityProviderKey = "kiro_idp"
    static let profileARNKey = "kiro_profile_arn"
    static let clientIDKey = "kiro_client_id"
    static let clientSecretKey = "kiro_client_secret"
    static let headers = ["User-Agent": "Cairn"]

    var signIn: KiroSignIn
    var http: any HTTPClient = URLSessionHTTPClient()

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws -> (label: String, credential: AccountCredential) {
        var tokens: OAuthTokens
        switch signIn {
        case .google, .github: tokens = try await socialSignIn(prompt: prompt)
        case .builderID: tokens = try await builderIDSignIn(prompt: prompt)
        }
        tokens.extras[Self.identityProviderKey] = signIn.rawValue
        let user = await userInfo(tokens)
        if let userID = user?.userID ?? user?.email { tokens.extras[OAuthTokens.identityKey] = "kiro:\(userID)" }
        return (user?.email ?? "Kiro Account", .oauth(tokens))
    }

    // MARK: Google and GitHub

    private func socialSignIn(prompt: @Sendable (LoginPrompt) async -> Void) async throws -> OAuthTokens {
        let start = try await Self.postJSON(
            Self.authServiceURL.appending(path: "oauth/device/authorization"),
            fields: ["clientId": Self.socialClientID, "loginProvider": signIn.rawValue],
            using: http
        )
        let device = try LoginHTTP.decode(KiroSocialDeviceCode.self, from: start)
        let verificationURL = try Self.verificationURL(device.verificationUriComplete, device.verificationUri)
        await prompt(.deviceCode(userCode: device.userCode, verificationURL: verificationURL))
        let interval = (device.intervalInMilliseconds ?? 5_000) / 1_000
        let expiresIn = (device.expiresInMilliseconds ?? 300_000) / 1_000
        let token: KiroSocialToken = try await DeviceCodePoller.poll(interval: interval, expiresIn: expiresIn) { [http] in
            let response = try await Self.postJSON(
                Self.authServiceURL.appending(path: "oauth/device/poll"),
                fields: ["deviceCode": device.deviceCode, "clientId": Self.socialClientID],
                using: http
            )
            // Kiro's own CLI keeps polling through a non-200 answer until the code expires.
            guard (200..<300).contains(response.statusCode) else { return .pending }
            guard let poll = try? JSONDecoder().decode(KiroSocialToken.self, from: response.body) else {
                return .failed("Kiro sign-in didn’t finish. Try signing in again.")
            }
            return switch poll.status ?? "" {
            case "authorized" where poll.accessToken?.isEmpty == false: .complete(poll)
            case "authorization_pending": .pending
            case "expired_token": .failed("The Kiro sign-in code expired. Try signing in again.")
            case "invalid_token": .failed("Kiro didn’t accept the sign-in. Try signing in again.")
            default: .failed("Kiro sign-in didn’t finish. Try signing in again.")
            }
        }
        guard let accessToken = token.accessToken else { throw LoginError.invalidResponse }
        var extras: [String: String] = [:]
        extras[Self.profileARNKey] = token.profileArn
        return OAuthTokens(
            accessToken: accessToken,
            refreshToken: token.refreshToken,
            expiresAt: Date().addingTimeInterval(token.expiresIn ?? 3_600),
            extras: extras
        )
    }

    // MARK: AWS Builder ID

    private func builderIDSignIn(prompt: @Sendable (LoginPrompt) async -> Void) async throws -> OAuthTokens {
        let register = try await Self.postAWSJSON(Self.oidcURL.appending(path: "client/register"), [
            "clientName": Self.clientName,
            "clientType": "public",
            "scopes": Self.scopes
        ], http: http)
        let client = try LoginHTTP.decode(KiroOIDCClient.self, from: register)
        let start = try await Self.postAWSJSON(Self.oidcURL.appending(path: "device_authorization"), [
            "clientId": client.clientId,
            "clientSecret": client.clientSecret,
            "startUrl": Self.builderIDStartURL
        ], http: http)
        let device = try LoginHTTP.decode(KiroOIDCDeviceCode.self, from: start)
        let verificationURL = try Self.verificationURL(device.verificationUriComplete, device.verificationUri)
        await prompt(.deviceCode(userCode: device.userCode, verificationURL: verificationURL))
        let token: KiroOIDCToken = try await DeviceCodePoller.poll(interval: device.interval ?? 5, expiresIn: device.expiresIn ?? 600) { [http] in
            let response = try await Self.postAWSJSON(Self.oidcURL.appending(path: "token"), [
                "clientId": client.clientId,
                "clientSecret": client.clientSecret,
                "deviceCode": device.deviceCode,
                "grantType": "urn:ietf:params:oauth:grant-type:device_code"
            ], http: http)
            if (200..<300).contains(response.statusCode),
               let token = try? JSONDecoder().decode(KiroOIDCToken.self, from: response.body), !token.accessToken.isEmpty {
                return .complete(token)
            }
            return switch Self.oidcError(response) {
            case "authorization_pending": .pending
            case "slow_down": .slowDown
            case "expired_token": .failed("The AWS Builder ID sign-in code expired. Try signing in again.")
            case "access_denied": .failed("AWS Builder ID didn’t accept the sign-in. Try signing in again.")
            default: .failed("AWS Builder ID sign-in didn’t finish. Try signing in again.")
            }
        }
        return OAuthTokens(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken,
            expiresAt: Date().addingTimeInterval(token.expiresIn ?? 3_600),
            extras: [Self.clientIDKey: client.clientId, Self.clientSecretKey: client.clientSecret]
        )
    }

    // MARK: Renewal

    /// Renews the account's own Kiro sign-in with the refresh token Cairn stored for it: Google and GitHub
    /// at Kiro's sign-in service, Builder ID at AWS SSO-OIDC with the client Cairn registered at sign-in.
    /// A refused refresh token is the expired sign-in; anything else fails this refresh only.
    static func refresh(
        _ refreshToken: String, extras: [String: String], http: any HTTPClient, now: Date
    ) async throws -> OAuthGrant {
        let response: HTTPResponse
        if extras[identityProviderKey] == KiroSignIn.builderID.rawValue {
            guard let clientID = extras[clientIDKey], let clientSecret = extras[clientSecretKey] else {
                AppLog.warn(LogTag.auth("kiro"), "Builder ID sign-in has no registered client to renew with")
                throw ProviderError.signInExpired(.kiro)
            }
            response = try await postAWSJSON(oidcURL.appending(path: "token"), [
                "clientId": clientID,
                "clientSecret": clientSecret,
                "refreshToken": refreshToken,
                "grantType": "refresh_token"
            ], http: http)
        } else {
            response = try await Self.postJSON(
                authServiceURL.appending(path: "refreshToken"), fields: ["refreshToken": refreshToken], using: http
            )
        }
        // Kiro's CLI treats 400, 401, and 403 from either issuer as a refused grant.
        if [400, 401, 403].contains(response.statusCode) {
            AppLog.warn(LogTag.auth("kiro"), "sign-in renewal refused with HTTP \(response.statusCode)")
            throw ProviderError.signInExpired(.kiro)
        }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.failed(response, now: now) }
        guard let token = try? JSONDecoder().decode(KiroRenewal.self, from: response.body), !token.accessToken.isEmpty else {
            throw ProviderError.invalidResponse
        }
        return OAuthGrant(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken,
            expiresAt: now.addingTimeInterval(token.expiresIn ?? 3_600)
        )
    }

    // MARK: Helpers

    /// The account's email and user id, from one usage read. A failed read leaves the default name.
    private func userInfo(_ tokens: OAuthTokens) async -> (email: String?, userID: String?)? {
        do {
            let response = try await KiroUsageClient(http: http).fetchUsageLimits(
                accessToken: tokens.accessToken, profileARN: tokens.extras[Self.profileARNKey], identityProvider: signIn
            )
            guard (200..<300).contains(response.statusCode) else { throw ProviderError.failed(response) }
            return KiroUsageMapper.userInfo(response.body)
        } catch {
            AppLog.warn(LogTag.auth("kiro"), "usage read after sign-in failed, naming the account Kiro Account: \(error.localizedDescription)")
            return nil
        }
    }

    /// The page where the user types the sign-in code opens in their browser, so it must be one of Kiro's or
    /// AWS's own: https, no credentials or port in the URL, on a known sign-in host. Any other is refused.
    static func verificationURL(_ candidates: String?...) throws -> URL {
        let urls = candidates.compactMap { $0.flatMap(URL.init(string:)) }
        guard let url = urls.first(where: { $0.scheme == "https" && $0.host?.isEmpty == false }) else {
            throw LoginError.invalidResponse
        }
        guard isTrustedSignInPage(url) else {
            AppLog.warn(LogTag.auth("kiro"), "sign-in returned a verification page on an unknown host: \(url.host ?? "")")
            throw LoginError.failed("Kiro sent a sign-in page Cairn doesn’t recognize, so it wasn’t opened.")
        }
        return url
    }

    static func isTrustedSignInPage(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased()
        else { return false }
        if ["kiro.dev", "awsapps.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return true }
        // AWS IAM Identity Center's device page: `device.sso.<region>.amazonaws.com`.
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count == 5 && labels[0] == "device" && labels[1] == "sso" && !labels[2].isEmpty
            && labels[3] == "amazonaws" && labels[4] == "com"
    }

    static func postAWSJSON(_ url: URL, _ body: [String: Any], http: any HTTPClient) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "POST",
            url: url,
            headers: headers.merging(["Content-Type": "application/json", "Accept": "application/json"]) { _, new in new },
            body: try JSONSerialization.data(withJSONObject: body),
            isSignInRedirect: stopsRedirect(from: url)
        ))
    }

    /// Kiro's sign-in service, with its codes and refresh tokens in the body.
    static func postJSON(_ url: URL, fields: [String: String], using http: any HTTPClient) async throws -> HTTPResponse {
        try await http.send(HTTPRequest(
            method: "POST",
            url: url,
            headers: ["Content-Type": "application/json"],
            body: try JSONSerialization.data(withJSONObject: fields),
            isSignInRedirect: stopsRedirect(from: url)
        ))
    }

    /// Kiro requests carry a code, a refresh token or a bearer token, so a redirect is followed only to
    /// another https URL on the same host and port (no port means 443). Any other is returned as the 3xx
    /// answer, never followed.
    static func stopsRedirect(from origin: URL) -> @Sendable (URL) -> Bool {
        let host = origin.host?.lowercased()
        let port = origin.port ?? 443
        return { target in
            !(target.scheme?.lowercased() == "https" && host != nil
                && target.host?.lowercased() == host && (target.port ?? 443) == port)
        }
    }

    /// SSO-OIDC names its error in `error`, or as an exception in `__type` or `x-amzn-errortype`.
    static func oidcError(_ response: HTTPResponse) -> String? {
        let json = ProviderParse.jsonObject(response.body)
        if let error = json?["error"] as? String { return error }
        guard let type = (json?["__type"] as? String) ?? response.header("x-amzn-errortype") else { return nil }
        // The type is `com.amazonaws.ssooidc#SlowDownException` or `SlowDownException:http://internal.amazon.com/coral/`.
        let name = type.split(separator: "#").last.flatMap { $0.split(separator: ":").first }.map(String.init) ?? ""
        return switch name {
        case "AuthorizationPendingException": "authorization_pending"
        case "SlowDownException": "slow_down"
        case "ExpiredTokenException": "expired_token"
        case "AccessDeniedException": "access_denied"
        default: nil
        }
    }
}

private struct KiroSocialDeviceCode: Decodable {
    let deviceCode: String
    let userCode: String
    let verificationUri: String?
    let verificationUriComplete: String?
    let expiresInMilliseconds: Double?
    let intervalInMilliseconds: Double?
}

private struct KiroSocialToken: Decodable, Sendable {
    let status: String?
    let accessToken: String?
    let refreshToken: String?
    let profileArn: String?
    let expiresIn: Double?
}

private struct KiroOIDCClient: Decodable {
    let clientId: String
    let clientSecret: String
}

private struct KiroOIDCDeviceCode: Decodable {
    let deviceCode: String
    let userCode: String
    let verificationUri: String?
    let verificationUriComplete: String?
    let expiresIn: Double?
    let interval: Double?
}

private struct KiroOIDCToken: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Double?
}

private struct KiroRenewal: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Double?
}
