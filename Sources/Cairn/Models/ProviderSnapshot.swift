import Foundation

struct ProviderSnapshot: Hashable, Sendable, Codable {
    let providerID: String
    let displayName: String
    var plan: String?
    var lines: [MetricLine]
    /// Range details read with these lines, keyed by descriptor key. Older snapshots carry only lines.
    var usageBreakdowns: [String: UsageBreakdown]?
    /// Row titles this reading renames, keyed by line label. Older snapshots carry none.
    var lineTitles: [String: String]?
    /// What the provider reported per day, for the history the Mac publishes to iCloud. Older snapshots carry none.
    var dailyUsage: DailyUsage?
    var notice: String?
    var refreshedAt: Date

    init(
        providerID: String,
        displayName: String,
        plan: String? = nil,
        lines: [MetricLine],
        notice: String? = nil,
        refreshedAt: Date = Date()
    ) {
        self.providerID = providerID
        self.displayName = displayName
        self.plan = plan
        self.lines = lines
        self.notice = notice
        self.refreshedAt = refreshedAt
    }

    func line(label: String) -> MetricLine? {
        lines.first { $0.label == label }
    }

    /// When the values stop counting as fresh: two of the provider's refresh intervals after the read.
    func staleAt(for kind: ProviderKind) -> Date { refreshedAt.addingTimeInterval(RefreshSetting.stalenessThreshold(for: kind)) }

    func isStale(at date: Date, for kind: ProviderKind) -> Bool { date >= staleAt(for: kind) }

    init(provider: Provider, plan: String?, lines: [MetricLine], notice: String? = nil, refreshedAt: Date = Date()) {
        self.init(providerID: provider.id, displayName: provider.displayName, plan: plan, lines: lines, notice: notice,
                  refreshedAt: refreshedAt)
    }
}

struct RefreshFailure: Error, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case rateLimited(retryAfter: TimeInterval?)
        case unreachable
        case refused
    }

    var message: String
    var kind: Kind
    /// The provider refused the account's sign-in or key (HTTP 401 or 403).
    var refusedSignIn = false
}

extension RefreshFailure {
    init(error: Error) {
        let kind: Kind = switch error {
        case ProviderError.rateLimited(let retryAfter): .rateLimited(retryAfter: retryAfter)
        case is URLError, ProviderError.connectionFailed, ProviderError.unreachable: .unreachable
        default: .refused
        }
        let refusedSignIn = switch error {
        case ProviderError.signInExpired, ProviderError.signInRequired, ProviderError.keyRejected: true
        case ProviderError.requestFailed(let status): status == 401 || status == 403
        default: false
        }
        let message = (error as? URLError)?.code == .timedOut
            ? "The provider took too long to respond. Cairn will try again shortly."
            : error.localizedDescription
        self.init(message: message, kind: kind, refusedSignIn: refusedSignIn)
    }
}
