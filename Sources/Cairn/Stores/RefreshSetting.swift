import Foundation

enum RefreshSetting {
    static let interval: TimeInterval = 5 * 60

    /// A forced refresh lets the next pass skip an account, so working refreshes can leave its values
    /// about two intervals old.
    static let stalenessThreshold = interval * 2

    static let failureBackoffBase = interval
    static let failureBackoffCap: TimeInterval = 60 * 60

    static let secondaryReadInterval: TimeInterval = 60 * 60
    static let forcedResetGrantsMinimumAge: TimeInterval = 15 * 60
    /// The least time between two requests a manual refresh sends for one account.
    static let manualRefreshFloor: TimeInterval = 60
    /// The longest random delay before an account's read in a scheduled pass.
    static let accountJitter: TimeInterval = 8

    /// How old an account's values get before a scheduled pass reads it again. Passes run every
    /// `interval`, so a longer one is reached on the first pass after it.
    static func interval(for kind: ProviderKind) -> TimeInterval {
        switch kind {
        case .claude: 10 * 60
        case .cursor, .copilot, .muse: 15 * 60
        case .antigravity: 20 * 60
        case .kagi: 60 * 60
        case .codex, .devin, .grok, .kiro, .ollama, .opencodeGo, .openrouter, .zai, .mistral: interval
        }
    }

    static func stalenessThreshold(for kind: ProviderKind) -> TimeInterval {
        interval(for: kind) * 2
    }
}
