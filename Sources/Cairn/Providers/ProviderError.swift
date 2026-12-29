import Foundation

enum ProviderError: Error, LocalizedError, Equatable {
    case signInExpired(ProviderKind)
    case signInRequired(String)
    case connectionFailed
    case invalidResponse
    case requestFailed(Int)
    case rateLimited(retryAfter: TimeInterval?)
    case unavailable(String)
    case keyRejected(String)
    /// A server between Cairn and the provider, such as a CLIProxyAPI hub, can't be reached.
    case unreachable(String)

    var errorDescription: String? {
        switch self {
        case .signInExpired(let kind): "\(kind.displayName) sign-in expired. Sign in again to keep reading usage."
        case .signInRequired(let message): message
        case .connectionFailed: "Connection failed. Check your internet connection and try again."
        case .invalidResponse: "Cairn couldn’t read the provider’s reply. Try again in a moment, or sign in again from the account’s page."
        case .requestFailed(let status): Self.requestFailedMessage(status)
        case .rateLimited: "The provider asked Cairn to wait before asking again."
        case .unavailable(let message): message
        case .keyRejected(let message): "\(message) Replace it on the account’s page."
        case .unreachable(let message): message
        }
    }

    /// A status the provider answered with, in words: never a bare "HTTP 403".
    static func requestFailedMessage(_ status: Int) -> String {
        switch status {
        case 401: "The provider rejected this account’s sign-in. Sign in again."
        case 403: "The provider refused this account’s request. Check that the account has access to usage."
        case 404: "The provider couldn’t find this account’s usage. It may have moved or been removed."
        case 408: "The provider took too long to respond. Cairn will try again shortly."
        case 429: "The provider asked Cairn to wait before asking again."
        case 500...599: "The provider is having trouble right now. Cairn will try again shortly."
        default: "The provider sent an unexpected response (status \(status))."
        }
    }

    static func isAuthFailure(_ response: HTTPResponse) -> Bool {
        response.statusCode == 401 || (response.statusCode == 403 && !isRateLimit(response))
    }

    /// GitHub sends its rate limits as 403 with `x-ratelimit-remaining: 0` or `retry-after`.
    private static func isRateLimit(_ response: HTTPResponse) -> Bool {
        response.statusCode == 429
            || (response.statusCode == 403 && (response.header("x-ratelimit-remaining") == "0" || response.header("retry-after") != nil))
    }

    static func requireSuccess(_ response: HTTPResponse, kind: ProviderKind) throws {
        if isAuthFailure(response) { throw ProviderError.signInExpired(kind) }
        guard (200..<300).contains(response.statusCode) else { throw ProviderError.failed(response) }
    }

    static func requireSuccessJSON(_ response: HTTPResponse, kind: ProviderKind) throws -> [String: Any] {
        try requireSuccess(response, kind: kind)
        guard let body = ProviderParse.jsonObject(response.body) else { throw ProviderError.invalidResponse }
        return body
    }

    static func failed(_ response: HTTPResponse, now: Date = Date()) -> ProviderError {
        isRateLimit(response) ? .rateLimited(retryAfter: response.retryAfter(now: now)) : .requestFailed(response.statusCode)
    }
}
