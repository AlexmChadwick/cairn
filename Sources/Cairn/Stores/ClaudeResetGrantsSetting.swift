import Foundation

/// Claude's reset grants are read and claimed only with Claude Code's User-Agent, so they stay off
/// until the user turns them on in Settings.
enum ClaudeResetGrantsSetting {
    static let key = "claudeResetGrants"
    static let info = "Uses Claude Code’s identity to read reset grants. Anthropic may not allow this."

    static var isEnabled: Bool { isEnabled(in: .standard) }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: key, default: false)
    }
}
