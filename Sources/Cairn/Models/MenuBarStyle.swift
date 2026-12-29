import Foundation

/// How the menu bar draws what Priority picks: a `text` strip of marks and values, or one `bars` icon
/// of up to five stacked usage bars.
enum MenuBarStyle: String, Hashable, Sendable, CaseIterable {
    case text
    case bars

    var label: String {
        switch self {
        case .text: "Text"
        case .bars: "Bars"
        }
    }
}
