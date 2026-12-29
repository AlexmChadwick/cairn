import Foundation

struct KagiUsageClient: Sendable {
    static let billingURL = URL(string: "https://kagi.com/settings/billing")!

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// One GET of the billing page, with the session token as Kagi's `kagi_session` cookie.
    /// A missing or rejected session answers 302 to `/signin` and then continues through OAuth to
    /// `account.kagi.com` (observed without a session on 9 November 2026). The redirect is not
    /// followed: following it would send the cookie off kagi.com and open a sign-in request.
    /// There is no documented usage JSON API; Kagi declined one in June 2025, and the public
    /// billing paths redirect to sign-in or 404. The token and the body are never logged.
    func fetchBilling(token: String) async throws -> HTTPResponse {
        var request = HTTPRequest(
            method: "GET",
            url: Self.billingURL,
            headers: [
                "Cookie": "kagi_session=\(token)",
                "Accept": "text/html"
            ],
            timeout: 15
        )
        request.isSignInRedirect = { KagiSignIn.shouldStopRedirect($0) }
        return try await http.send(request)
    }
}

/// Kagi's signed-out billing read. The first response is a redirect to sign-in. The page at the
/// end of that chain is the account host's login form, titled "Sign in or sign up to Kagi".
enum KagiSignIn {
    static func isSignIn(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        if host == "account.kagi.com" { return true }
        let path = url.path.lowercased()
        if path == "/signin" || path.hasPrefix("/signin/") { return true }
        if path == "/login" || path.hasPrefix("/login/") || path.hasPrefix("/loginname") { return true }
        if path == "/oauth" || path.hasPrefix("/oauth/") || path == "/oauth2" || path.hasPrefix("/oauth2/") {
            return true
        }
        return false
    }

    /// Stop a redirect that would send `kagi_session` off `kagi.com`, or into a sign-in path.
    /// Same-host hops that are not sign-in may still be followed.
    static func shouldStopRedirect(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        if host != "kagi.com" { return true }
        return isSignIn(url)
    }

    /// A redirect to sign-in, or a response that already landed there. A 3xx to somewhere else is
    /// not an expired session.
    static func isSignedOut(_ response: HTTPResponse, base: URL = KagiUsageClient.billingURL) -> Bool {
        if let final = response.finalURL, isSignIn(final) { return true }
        guard (300..<400).contains(response.statusCode), let location = location(in: response) else { return false }
        let resolved = URL(string: location, relativeTo: response.finalURL ?? base)?.absoluteURL
        return resolved.map(isSignIn) ?? false
    }

    /// The signed-out page itself, checked only after no billing detail was recognized.
    /// "Welcome to Kagi" also sits in the signed-in footer, so that phrase alone says nothing.
    /// The old marketing homepage is recognized only when all of its markers are present.
    static func looksLikeSignInPage(_ html: String) -> Bool {
        let title = pageTitle(html).lowercased()
        if title.contains("sign in") && title.contains("kagi") { return true }
        let marketing = [
            "Kagi Search - A Premium Search Engine",
            "Welcome to Kagi",
            "paid search engine that gives power back to the user"
        ]
        let readable = KagiBillingHTML.flattenedText(html)
        if marketing.allSatisfy({ readable.contains($0) }) { return true }
        return formAction(in: html).contains { action in
            let lower = action.lowercased()
            return lower.contains("/login") || lower.contains("/signin") || lower.contains("/oauth")
        }
    }

    private static func location(in response: HTTPResponse) -> String? {
        let value = response.header("location")
            ?? response.headers.first { $0.key.lowercased() == "location" }?.value
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private static func pageTitle(_ html: String) -> String {
        guard let open = html.range(of: "<title", options: .caseInsensitive),
              let start = html[open.upperBound...].firstIndex(of: ">"),
              let close = html.range(
                of: "</title>", options: .caseInsensitive, range: html.index(after: start)..<html.endIndex)
        else { return "" }
        return KagiBillingHTML.flattenedText(String(html[html.index(after: start)..<close.lowerBound]))
    }

    private static func formAction(in html: String) -> [String] {
        var actions: [String] = []
        var cursor = html.startIndex
        while let form = html.range(of: "<form", options: .caseInsensitive, range: cursor..<html.endIndex),
              let formEnd = html.range(of: ">", range: form.upperBound..<html.endIndex) {
            if let action = attributeValue(of: "action", in: String(html[form.upperBound..<formEnd.lowerBound])) {
                actions.append(action)
            }
            cursor = formEnd.upperBound
        }
        return actions
    }

    private static func attributeValue(of name: String, in tag: String) -> String? {
        guard let attribute = tag.range(of: name, options: .caseInsensitive) else { return nil }
        for quote in ["\"", "'"] {
            guard let opening = tag.range(of: quote, range: attribute.upperBound..<tag.endIndex),
                  let closing = tag.range(of: quote, range: opening.upperBound..<tag.endIndex) else { continue }
            return String(tag[opening.upperBound..<closing.lowerBound])
        }
        return nil
    }
}
