import Foundation

/// The wording of the confirmations that guard actions which delete or overwrite something.
struct DestructiveConfirmation: Equatable {
    let title: String
    let message: String
    let confirmLabel: String

    static func uninstallTerminalHelper(path: String) -> DestructiveConfirmation {
        DestructiveConfirmation(
            title: "Uninstall the Terminal Helper?",
            message: "This removes the cairn command at \(path). The Cairn app isn’t affected.",
            confirmLabel: "Uninstall Terminal Helper"
        )
    }

    static let stopPublishingToICloud = DestructiveConfirmation(
        title: "Stop Publishing to iCloud?",
        message: "This deletes this Mac’s usage record from your iCloud, so Cairn for iPhone stops showing it. You can turn it back on at any time.",
        confirmLabel: "Stop Publishing"
    )

    static func replaceKey(field: String) -> DestructiveConfirmation {
        DestructiveConfirmation(
            title: "Replace the \(field)?",
            message: "Once Cairn accepts the new \(field.lowercased()), it replaces the saved one on this Mac. The old one can’t be recovered. A refused \(field.lowercased()) changes nothing.",
            confirmLabel: "Replace \(field)"
        )
    }
}
