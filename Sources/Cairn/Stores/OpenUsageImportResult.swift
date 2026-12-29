import Foundation

/// What an import did, in the four groups the result screen shows: imported, already in Cairn,
/// couldn't import, and not imported, each with its reason.
struct OpenUsageImportResult: Equatable {
    struct Item: Equatable {
        /// A provider id or `CLIProxyHub.markID` for the row's icon, or nil for a setting.
        var icon: String?
        let title: String
        var detail: String?
    }

    /// Accounts added, including OpenUsage 0.7.x keys.
    var importedAccounts: [Item] = []
    /// Hubs connected. Their accounts arrive on the hub's first refresh.
    var connectedHubs: [Item] = []
    var settingsCopied: [String] = []
    var layoutCarried = false
    var proxyConfigCopied = false
    /// Named after the Cairn account each one matched.
    var alreadyInCairn: [Item] = []
    var failed: [Item] = []
    var notImported: [Item] = []

    var importedAnything: Bool {
        !importedAccounts.isEmpty || !connectedHubs.isEmpty || !settingsCopied.isEmpty || layoutCarried || proxyConfigCopied
    }

    /// Everything that came over, as the result screen lists it.
    var imported: [Item] {
        var items = importedAccounts + connectedHubs
        if !settingsCopied.isEmpty {
            items.append(.init(title: "Settings", detail: settingsCopied.formatted(.list(type: .and))))
        }
        if layoutCarried {
            items.append(.init(title: "Priority Order", detail: "Your order, pins, and hidden metrics"))
        }
        if proxyConfigCopied {
            items.append(.init(title: "Proxy Settings", detail: "Takes effect the next time Cairn opens"))
        }
        return items
    }

    var title: String {
        if importedAnything { return failed.isEmpty ? "Import Complete" : "Import Partly Complete" }
        return failed.isEmpty ? "Nothing New to Import" : "Nothing Imported"
    }

    /// One or two plain sentences: what came over, then what was skipped or failed.
    var message: String {
        var done: [String] = []
        if !importedAccounts.isEmpty { done.append("added \(Self.count(importedAccounts.count, "account"))") }
        if !connectedHubs.isEmpty { done.append("connected \(Self.count(connectedHubs.count, "CLIProxyAPI hub"))") }
        if !settingsCopied.isEmpty { done.append("copied \(Self.count(settingsCopied.count, "setting"))") }
        if layoutCarried { done.append("carried over your Priority order") }
        if proxyConfigCopied { done.append("copied your proxy settings") }
        var sentences: [String] = []
        if !done.isEmpty {
            sentences.append("Cairn \(done.formatted(.list(type: .and))).")
        }
        let signInAgain = importedAccounts.count { $0.detail == OpenUsageImportedSignIn.message }
        if signInAgain > 0 {
            sentences.append("\(Self.count(signInAgain, "account")) \(signInAgain == 1 ? "needs" : "need") Sign In Again.")
        }
        if !alreadyInCairn.isEmpty {
            let hubs = alreadyInCairn.filter { $0.icon == CLIProxyHub.markID }.count
            let noun = hubs == 0 ? "account" : hubs == alreadyInCairn.count ? "hub" : "item"
            let verb = alreadyInCairn.count == 1 ? "was" : "were"
            sentences.append("\(Self.count(alreadyInCairn.count, noun)) \(verb) already in Cairn.")
        }
        if !failed.isEmpty {
            sentences.append("\(Self.count(failed.count, "item")) couldn’t be imported.")
        }
        if sentences.isEmpty {
            sentences.append("OpenUsage saved nothing Cairn can import.")
        }
        return sentences.joined(separator: " ")
    }

    /// Why a 0.7.x key file the preview listed came to nothing once the import opened it.
    static let noLegacyKey = "OpenUsage’s 0.7 key file for it has no usable API key. Add the key in Cairn from Accounts."

    private static func count(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}
