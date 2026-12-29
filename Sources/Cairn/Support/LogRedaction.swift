import Foundation

enum LogRedaction {
    static func redactLogMessage(_ message: String) -> String {
        message
            .replacing(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+/, with: "[REDACTED]")
            .replacing(/(?:sk-|pk-|api_|key_|secret_)[A-Za-z0-9_-]{12,}/, with: "[REDACTED]")
            // Cookie values the providers send as headers, e.g. Cookie: kagi_session=... or
            // Cookie: WorkosCursorSessionToken=.... Redact the whole header; it is credential-only.
            .replacing(/(?i)cookie:\s*[^\n]+/, with: "Cookie: [REDACTED]")
            // Session cookies and query-string credentials that arrive as name=value pairs.
            .replacing(/(?i)(kagi_session|session_token|access_token|api_key|token|secret|password)=[^&\s"')]+/) { match in
                "\(match.output.1)=[REDACTED]"
            }
            // OAuth callback and token-exchange pairs. `\b` keeps names like status_code= untouched.
            .replacing(/(?i)\b(code_verifier|code)=[^&\s"')]+/) { match in
                "\(match.output.1)=[REDACTED]"
            }
            // The same names as JSON members, e.g. {"access_token":"..."} in an error description.
            .replacing(/(?i)"(kagi_session|session_token|access_token|refresh_token|id_token|api_key|apiKey|token|secret|password)"\s*:\s*"[^"]*"/) { match in
                "\"\(match.output.1)\":\"[REDACTED]\""
            }
            // Bearer scheme tokens that are not JWTs and so escape the pattern above, in any case and
            // however short the token is.
            .replacing(#/(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{6,}/#, with: "Bearer [REDACTED]")
            // GitHub OAuth and personal access tokens (Copilot signs in with GitHub).
            .replacing(/(?:gh[opusr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})/, with: "[REDACTED]")
            // Non-Bearer Authorization schemes and the x-api-key header (Mistral enterprise).
            .replacing(#/(?i)\bAuthorization:\s*(?:Basic|Token|Digest)\s+\S+/#, with: "Authorization: [REDACTED]")
            .replacing(#/(?i)\bx-api-key:\s*\S+/#, with: "x-api-key: [REDACTED]")
            .replacing(/account=[^,\s]+/, with: "account=[REDACTED]")
            .replacing(/\/(?:Users|home|opt|private|var|tmp|Applications)\/[^\s"')]+/, with: "[PATH]")
    }

    /// Text that leaves the Mac in a published record: redacted like a log line and cut to `limit`
    /// characters, so an unexpected error message cannot carry a secret or run on without bound.
    static func publishable(_ message: String, limit: Int = 240) -> String {
        let redacted = redactLogMessage(message)
        guard redacted.count > limit else { return redacted }
        return String(redacted.prefix(limit)) + "…"
    }

    /// A log-safe description of a stored-data failure: the error's type and, for a decoding error, the
    /// coding path, never the error's own text, which can echo values.
    static func describeDecodeFailure(_ error: Error) -> String {
        let type = String(describing: Swift.type(of: error))
        guard let decoding = error as? DecodingError else { return type }
        let (kind, context): (String, DecodingError.Context) = switch decoding {
        case .typeMismatch(_, let c): ("type mismatch", c)
        case .valueNotFound(_, let c): ("value not found", c)
        case .keyNotFound(_, let c): ("key not found", c)
        case .dataCorrupted(let c): ("data corrupted", c)
        @unknown default: ("unknown", DecodingError.Context(codingPath: [], debugDescription: ""))
        }
        let path = context.codingPath.map(\.stringValue).joined(separator: ".")
        return "\(type) (\(kind)) at \(path.isEmpty ? "the top level" : path)"
    }
}
