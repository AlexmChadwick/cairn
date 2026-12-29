import Foundation

/// Kagi's sign-in: the user pastes a Session Link once. Only the token the link carries is stored,
/// in the app's Keychain; Kagi never sees the Mac, and the Kagi password is never asked for and
/// never stored. Kagi has no API and no token renewal, so a check of the link is one read of the
/// billing page, and a rejected link always means pasting a fresh one.
struct KagiLogin: ProviderLogin {
    var http: any HTTPClient = URLSessionHTTPClient()

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws
        -> (label: String, credential: AccountCredential) {
        var iterator = pastedCode.makeAsyncIterator()
        guard let paste = await iterator.next() else { throw LoginError.cancelled }
        guard let token = KagiSessionToken.parse(paste) else {
            throw LoginError.failed(
                "Paste the Session Link from Kagi Settings, Account. The link looks like a kagi.com address with a token, or paste the token itself."
            )
        }
        let account = Account(kind: .kagi, label: ProviderKind.kagi.displayName)
        let runtime = await AccountProviderRuntime(account: account, vault: KeychainCredentialVault(), http: http)
        do {
            try await runtime.readSnapshot(using: .apiKey(token))
        } catch ProviderError.keyRejected(let message) {
            throw ProviderError.unavailable("\(message) Copy a fresh Session Link from Kagi Settings, Account.")
        }
        return (ProviderKind.kagi.displayName, .apiKey(token))
    }
}
