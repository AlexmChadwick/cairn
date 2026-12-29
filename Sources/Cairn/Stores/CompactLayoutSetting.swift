import Foundation

/// Compact Layout tightens the dashboard's spacing so more accounts fit without scrolling. Off by
/// default, which keeps the regular layout.
enum CompactLayoutSetting {
    static let key = "compactLayout"

    static var isEnabled: Bool { isEnabled(in: .standard) }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: key, default: false)
    }
}
