import CoreGraphics
import Foundation

/// What the dashboard should show when there is nothing to meter, or while the first
/// read is still in flight. Compact and the split detail share this so they cannot disagree.
enum DashboardReading: Equatable, Sendable {
    case initialLoad
    case ready
    case waiting
    case signedOut(String)
    case restricted(String)
    case unavailable(String)

    struct EmptyContent: Equatable, Sendable {
        var title: String
        var symbol: String
        var message: String
    }

    var empty: EmptyContent? {
        switch self {
        case .initialLoad, .ready:
            nil
        case .waiting:
            EmptyContent(
                title: DashboardCopy.waitingForYourMacs,
                symbol: "icloud",
                message: DashboardCopy.publishFromMac
            )
        case .signedOut(let message):
            EmptyContent(title: "Sign In to iCloud", symbol: "person.icloud", message: message)
        case .restricted(let message):
            EmptyContent(title: "iCloud Restricted", symbol: "lock.icloud", message: message)
        case .unavailable(let message):
            EmptyContent(title: "iCloud Unavailable", symbol: "icloud.slash", message: message)
        }
    }

    /// `hasContent` keeps the last reading on screen. A later refresh must not blank a
    /// waiting or signed-out page just because `isLoading` flipped on.
    static func resolve(
        hasContent: Bool,
        isLoading: Bool,
        isOffline: Bool,
        lastError: String?,
        didRefresh: Bool
    ) -> DashboardReading {
        if hasContent { return .ready }
        if let lastError, !isOffline {
            if lastError == UsageSyncReader.accountMessage(for: .noAccount) {
                return .signedOut(lastError)
            }
            if lastError == UsageSyncReader.accountMessage(for: .restricted) {
                return .restricted(lastError)
            }
            return .unavailable(lastError)
        }
        if isOffline, let lastError {
            return .unavailable(lastError)
        }
        if isLoading, !didRefresh {
            return .initialLoad
        }
        if didRefresh {
            return .waiting
        }
        return .initialLoad
    }
}

/// Tabletop fold: glanceable totals on the upper half, buttons on the lower half.
enum TabletopPane: Equatable, Sendable {
    case summary
    case controls

    static let verticalOrder: [TabletopPane] = [.summary, .controls]

    var allowsInteractiveControls: Bool {
        switch self {
        case .summary: false
        case .controls: true
        }
    }
}

enum AggregateColumns {
    /// Accessibility sizes get one column so dollar amounts wrap instead of scaling away.
    static func count(proposed: Int, accessibilitySize: Bool) -> Int {
        if accessibilitySize { return 1 }
        return max(1, proposed)
    }
}

/// Provider marks and rings scale with Dynamic Type, but stop growing so a row at AX5 keeps
/// room for its text.
enum MarkSizing: Sendable {
    static let ringCap: CGFloat = 64
    static let noticeCap: CGFloat = 48
    static let cardCap: CGFloat = 56

    static func limit(_ side: CGFloat, to cap: CGFloat) -> CGFloat {
        min(side, cap)
    }
}

enum AccountSpeech {
    static func label(provider: String, account: String?, plan: String?) -> String {
        [provider.nilIfBlank, account?.nilIfBlank, plan?.nilIfBlank]
            .compactMap { $0 }
            .joined(separator: ", ")
    }
}
