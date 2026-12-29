import Foundation

extension AccountProviderRuntime {
    /// Kiro's credits read with the account's own sign-in, renewed once when Kiro refuses the token.
    /// Kiro refuses a token with a 403 more often than a 401, so its refusal check stands in for the 401.
    func refreshKiro(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .oauth(let stored) = credential else { throw ProviderError.invalidResponse }
        let extras = stored.extras
        let identityProvider = extras[KiroLogin.identityProviderKey].flatMap(KiroSignIn.init(rawValue:))
        let client = KiroUsageClient(http: http)
        let (_, response) = try await authorizedRead(
            credential,
            grant: { refreshToken, http, now in
                try await KiroLogin.refresh(refreshToken, extras: extras, http: http, now: now)
            },
            read: { tokens in
                try await client.fetchUsageLimits(
                    accessToken: tokens.accessToken,
                    profileARN: tokens.extras[KiroLogin.profileARNKey],
                    identityProvider: identityProvider
                )
            },
            refuses: KiroUsageClient.isTokenRefusal
        )
        if let reason = KiroUsageMapper.refusalReason(response.body), !(200..<300).contains(response.statusCode) {
            AppLog.warn(.http, "\(account.cardID) Kiro refused the usage read (HTTP \(response.statusCode))")
            if let message = KiroUsageMapper.refusalMessage(reason: reason) { throw ProviderError.unavailable(message) }
        }
        if KiroUsageClient.isTokenRefusal(response) { throw ProviderError.signInExpired(.kiro) }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.failed(response, now: now()) }
        return try KiroUsageMapper.map(response.body)
    }
}
