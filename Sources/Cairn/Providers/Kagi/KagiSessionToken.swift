import Foundation

/// The token a Kagi Session Link carries. Kagi documents the link as
/// `https://kagi.com/search` with a `token` query parameter (Settings → Account, or the Control
/// Center copy button) and documents `kagi_session` as the session cookie. The community tools that
/// read billing send the link's token as that cookie. Kagi does not document that the two strings
/// are equal; a live session is what confirms it. Only the token is stored, and it is never logged.
///
/// A paste may be an https link on exactly `kagi.com` (with or without extra parameters such as
/// `q=%s`), a percent-encoded form of that link, or the bare token with no `token=` prefix. A
/// bare `token=` string, http links, and lookalike hosts are refused.
enum KagiSessionToken {
    static func parse(_ paste: String) -> String? {
        let trimmed = unwrap(paste.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return nil }

        if looksLikeURL(trimmed) {
            return tokenFromURLPaste(trimmed)
        }
        if let decoded = trimmed.removingPercentEncoding, decoded != trimmed, looksLikeURL(decoded) {
            return tokenFromURLPaste(decoded)
        }

        // Bare token path: refuse a `token=` prefix (including an empty `token=`).
        if trimmed.lowercased().hasPrefix("token=") { return nil }
        return bare(trimmed)
    }

    /// Quotes and angle brackets a chat or mail client wraps around a copied link.
    private static func unwrap(_ raw: String) -> String {
        var text = raw
        let wrappers: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("<", ">"), ("“", "”"), ("‘", "’")]
        for (open, close) in wrappers where text.first == open && text.last == close && text.count >= 2 {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func looksLikeURL(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("://") || lower.hasPrefix("http")
    }

    private static func tokenFromURLPaste(_ text: String) -> String? {
        if let token = tokenFromAcceptedURLString(text) { return token }
        if let decoded = text.removingPercentEncoding, decoded != text {
            return tokenFromAcceptedURLString(decoded)
        }
        return nil
    }

    private static func tokenFromAcceptedURLString(_ text: String) -> String? {
        guard let url = URL(string: text) else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "https" else { return nil }
        guard let host = url.host?.lowercased(), host == "kagi.com" else { return nil }
        return tokenQuery(in: text)
    }

    /// The `token` query value. A longer name such as `sessiontoken` does not count.
    private static func tokenQuery(in text: String) -> String? {
        var search = text.startIndex
        while let start = text.range(of: "token=", options: [.caseInsensitive], range: search..<text.endIndex) {
            let precededByName = start.lowerBound > text.startIndex
                && isNameCharacter(text[text.index(before: start.lowerBound)])
            if !precededByName {
                let raw = String(text[start.upperBound...].prefix { !isDelimiter($0) })
                if let token = valid(decodeQuery(raw)) { return token }
            }
            search = start.upperBound
        }
        return nil
    }

    private static func isNameCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }

    private static func isDelimiter(_ character: Character) -> Bool {
        character.isWhitespace || character == "&" || character == "#" || character == ";"
            || character == "\"" || character == "'" || character == "<" || character == ">"
            || character == "”" || character == "“"
    }

    /// Percent-decode a query value. `+` is left as `+`; it is not a form-encoded space.
    private static func decodeQuery(_ raw: String) -> String {
        guard raw.contains("%"), let decoded = raw.removingPercentEncoding else { return raw }
        return decoded
    }

    private static func bare(_ text: String) -> String? {
        valid(decodeQuery(text))
    }

    /// Cookie-safe: a semicolon would split the `Cookie` header, and a space or URL is not a token.
    private static func valid(_ token: String) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 4_096 else { return nil }
        guard !trimmed.contains(where: { $0.isWhitespace || $0 == ";" || $0.isNewline }) else { return nil }
        guard !trimmed.contains("://") else { return nil }
        return trimmed
    }
}
