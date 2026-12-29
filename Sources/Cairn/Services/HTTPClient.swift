import Foundation

struct HTTPRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String] = [:]
    var body: Data?
    var timeout: TimeInterval = 15
    /// When set, a redirect whose URL this accepts is returned as the 3xx response instead of followed.
    /// Kagi uses it so a signed-out billing read stops at sign-in and never continues into OAuth.
    var isSignInRedirect: (@Sendable (URL) -> Bool)? = nil

    var carriesSensitiveAuth: Bool {
        headers.keys.contains { key in
            let lower = key.lowercased()
            return lower == "authorization" || lower == "cookie"
        }
    }
}

struct HTTPResponse: Sendable {
    var statusCode: Int
    var headers: [String: String]
    var body: Data
    /// The URL the client actually landed on. Nil when the caller built the response itself.
    var finalURL: URL? = nil

    func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    var date: Date? {
        header("Date").flatMap { Self.httpDateFormatter.date(from: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    func retryAfter(now: Date = Date()) -> TimeInterval? {
        guard let value = header("Retry-After")?.trimmingCharacters(in: .whitespaces) else { return nil }
        let seconds = TimeInterval(value) ?? Self.httpDateFormatter.date(from: value).map { $0.timeIntervalSince(now) }
        guard let seconds, seconds.isFinite, seconds > 0 else { return nil }
        return min(seconds, RefreshSetting.failureBackoffCap)
    }

    private static let httpDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()
}

protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

struct URLSessionHTTPClient: HTTPClient {
    private static let session = URLSession(configuration: sessionConfiguration(proxy: ProxyConfig.load()))

    /// Test-only URLProtocol classes prepended onto ephemeral sessions. Nil in production.
    /// Locked because XCTest setUp and URLSession configuration may race across suites.
    private static let testProtocolLock = NSLock()
    nonisolated(unsafe) private static var _testProtocolClasses: [AnyClass]?

    static var testProtocolClasses: [AnyClass]? {
        get {
            testProtocolLock.lock(); defer { testProtocolLock.unlock() }
            return _testProtocolClasses
        }
        set {
            testProtocolLock.lock(); defer { testProtocolLock.unlock() }
            _testProtocolClasses = newValue
        }
    }

    static func sessionConfiguration(proxy: ProxyConfig?) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        if let testProtocolClasses {
            configuration.protocolClasses = testProtocolClasses + (configuration.protocolClasses ?? [])
        }
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.proxyConfigurations = proxy.map { [$0.proxyConfiguration] } ?? []
        return configuration
    }

    static func sameHostRedirect(from origin: URL) -> @Sendable (URL) -> Bool {
        let host = origin.host?.lowercased()
        let port = origin.port ?? (origin.scheme?.lowercased() == "http" ? 80 : 443)
        let scheme = origin.scheme?.lowercased()
        return { target in
            guard target.scheme?.lowercased() == scheme,
                  let targetHost = target.host?.lowercased(),
                  targetHost == host,
                  (target.port ?? (target.scheme?.lowercased() == "http" ? 80 : 443)) == port
            else {
                return true
            }
            return false
        }
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var shouldStopRedirect = request.isSignInRedirect
        if request.carriesSensitiveAuth {
            let sameHost = Self.sameHostRedirect(from: request.url)
            if let custom = shouldStopRedirect {
                shouldStopRedirect = { custom($0) || sameHost($0) }
            } else {
                shouldStopRedirect = sameHost
            }
        }
        if let shouldStopRedirect {
            return try await send(request, stoppingWhen: shouldStopRedirect)
        }
        return try await send(request, session: Self.session)
    }

    /// A session that does not follow a sign-in redirect and does not keep cookies the redirect sets.
    private func send(_ request: HTTPRequest, stoppingWhen isSignIn: @escaping @Sendable (URL) -> Bool) async throws -> HTTPResponse {
        let configuration = Self.sessionConfiguration(proxy: ProxyConfig.load())
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        let delegate = SignInRedirectGuard(isSignIn: isSignIn)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await send(request, session: session)
    }

    private func send(_ request: HTTPRequest, session: URLSession) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url, timeoutInterval: request.timeout)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.allHTTPHeaderFields = request.headers

        let start = ContinuousClock.now
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPClientError.invalidResponse
        }

        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            headers[String(describing: key).lowercased()] = String(describing: value)
        }
        let result = HTTPResponse(statusCode: http.statusCode, headers: headers, body: data, finalURL: http.url)
        AppLog.debug(.http, Self.diagnostic(for: request, response: result, duration: ContinuousClock.now - start))
        return result
    }

    static func diagnostic(for request: HTTPRequest, response: HTTPResponse, duration: Duration) -> String {
        let milliseconds = Int((duration / .milliseconds(1)).rounded())
        let path = request.url.path()
        // Claude puts the organization UUID from its profile response in this request path.
        let diagnosticPath = if path.hasPrefix("/api/organizations/"), path.hasSuffix("/reset_rate_limits") {
            "/api/organizations/[REDACTED]/reset_rate_limits"
        } else {
            path
        }
        let endpoint = (request.url.host() ?? "") + diagnosticPath
        return "\(request.method) \(endpoint) -> \(response.statusCode) (\(milliseconds) ms)"
    }
}

enum HTTPClientError: Error, LocalizedError {
    case invalidResponse

    var errorDescription: String? {
        "Cairn couldn’t read the server’s reply. Try again in a moment."
    }
}

/// Test probe for `SignInRedirectGuard`. Counts stop/follow decisions so a URLProtocol stub
/// can prove the macOS 15 completion-handler delegate was actually invoked.
enum SignInRedirectGuardStats {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _stops = 0
    nonisolated(unsafe) private static var _follows = 0

    static var stops: Int {
        lock.lock(); defer { lock.unlock() }
        return _stops
    }

    static var follows: Int {
        lock.lock(); defer { lock.unlock() }
        return _follows
    }

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        _stops = 0
        _follows = 0
    }

    fileprivate static func recordStop() {
        lock.lock(); defer { lock.unlock() }
        _stops += 1
    }

    fileprivate static func recordFollow() {
        lock.lock(); defer { lock.unlock() }
        _follows += 1
    }
}

/// Stops a redirect the caller has marked as sign-in. Uses the macOS 15
/// `URLSessionTaskDelegate` completion-handler signature. `completionHandler(nil)` returns that
/// 3xx response instead of requesting the next URL, so the session cookie is not sent onward.
final class SignInRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let isSignIn: @Sendable (URL) -> Bool

    init(isSignIn: @escaping @Sendable (URL) -> Bool) {
        self.isSignIn = isSignIn
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url, !isSignIn(url) else {
            SignInRedirectGuardStats.recordStop()
            completionHandler(nil)
            return
        }
        SignInRedirectGuardStats.recordFollow()
        completionHandler(request)
    }
}
