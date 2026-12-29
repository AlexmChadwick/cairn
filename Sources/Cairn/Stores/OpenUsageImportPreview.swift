import Foundation

/// The accounts, hubs, and leftover files OpenUsage saved, read one entry at a time so a single entry
/// this build cannot decode still leaves the rest readable, as `AccountStore.load` does for Cairn.
struct OpenUsageSavedData {
    struct Entry {
        /// Nil for an entry this build cannot decode.
        let account: Account?
        let rawKind: String?
        let label: String?
    }

    /// In the order OpenUsage added them, which is the order Cairn adds them in.
    let entries: [Entry]
    let hubs: [CLIProxyHub]

    var accounts: [Account] { entries.compactMap(\.account) }
    /// The accounts the user signed in to directly. A hub's accounts come with the hub.
    var directAccounts: [Account] { accounts.filter { $0.hub == nil } }

    init(defaults: OpenUsageDefaults) {
        entries = Self.entries(in: defaults)
        hubs = defaults.data(forKey: OpenUsageImport.hubsKey).flatMap { data in
            do {
                return try JSONDecoder().decode([CLIProxyHub].self, from: data)
            } catch {
                AppLog.warn(.config, "OpenUsage import: cannot read OpenUsage's hub list: \(error.localizedDescription)")
                return nil
            }
        } ?? []
    }

    private static func entries(in defaults: OpenUsageDefaults) -> [Entry] {
        guard let data = defaults.data(forKey: OpenUsageImport.accountsKey) else { return [] }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            AppLog.warn(.config, "OpenUsage import: OpenUsage's account list is not a JSON array")
            return []
        }
        let entries = list.map { value -> Entry in
            let object = value as? [String: Any]
            let account = (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed))
                .flatMap { try? JSONDecoder().decode(Account.self, from: $0) }
            return Entry(account: account, rawKind: object?["kind"] as? String, label: object?["label"] as? String)
        }
        // Readable entries by when they were added; unreadable ones keep their place after them.
        return entries.filter { $0.account != nil }.sorted { $0.account!.addedAt < $1.account!.addedAt }
            + entries.filter { $0.account == nil }
    }

    /// The providers with a 0.7.x `{"apiKey": "<key>"}` file in OpenUsage's config folder that 0.8 never
    /// took. 0.8 marks each file done once it imported, refused, or skipped it, so a marked file whose
    /// account is gone was removed by the user and stays out. Checks only that the file exists, so the
    /// preview can call it; the import finds out whether it holds a usable key.
    func legacyKeyKinds(in source: OpenUsageSource) -> [ProviderKind] {
        [ProviderKind.openrouter, .zai].filter { kind in
            !accounts.contains(where: { $0.kind == kind })
                && !source.defaults.bool(forKey: "openusage.apiKeyFiles.v1.imported.\(kind.rawValue)")
                && !Self.wasTurnedOff(kind, in: source.defaults)
                && source.keyFileChecks.exists(at: Self.keyFile(kind, in: source))
        }
    }

    static func keyFile(_ kind: ProviderKind, in source: OpenUsageSource) -> URL {
        source.home.appending(path: "\(OpenUsageImport.configDirectory)/\(kind.rawValue).json")
    }

    /// 0.7.x saved the providers it had on, or, before that list existed, the ones the user turned off.
    private static func wasTurnedOff(_ kind: ProviderKind, in defaults: OpenUsageDefaults) -> Bool {
        let isKind = { (id: String) in id.prefix { $0 != "@" } == kind.rawValue }
        if let enabled = defaults.stringArray(forKey: OpenUsageLayoutKeys.enabledProviders) {
            return !enabled.contains(where: isKind)
        }
        return defaults.stringArray(forKey: "openusage.disabledProviders.v1")?.contains(where: isKind) ?? false
    }
}

/// OpenUsage's layout keys, and the Cairn names its 0.7.x leftovers carry over under.
enum OpenUsageLayoutKeys {
    static let enabledProviders = "openusage.enabledProviders.v1"
    /// 0.7.x leftovers, used only when OpenUsage saved no 0.8 layout. Cairn seeds a new account from
    /// them under its own `cairn.` names (`LayoutV1Keys`).
    static let legacy: [(from: String, to: String)] = [
        ("openusage.layout.v1", "cairn.layout.v1"),
        ("openusage.layout.v1.providerOrder", "cairn.layout.v1.providerOrder"),
        ("openusage.layout.v1.metricOrderByProvider", "cairn.layout.v1.metricOrderByProvider"),
        ("openusage.layout.v1.menuBarPins", "cairn.layout.v1.menuBarPins"),
        (enabledProviders, "cairn.enabledProviders.v1"),
    ]

    static func hasLegacy(in defaults: OpenUsageDefaults) -> Bool {
        legacy.contains { defaults.object(forKey: $0.from) != nil }
    }
}

/// What the import sheet shows before the user runs it. The preview reads OpenUsage's defaults and
/// checks whether its config files exist; it opens no OpenUsage file and never reaches either app's
/// Keychain, so viewing it can never prompt.
struct OpenUsageImportPreview: Equatable {
    struct AccountRow: Equatable, Identifiable {
        let id: String
        let kind: ProviderKind
        let label: String
        /// Already in Cairn, or where the account comes from when it isn't OpenUsage's account list.
        let note: String?
    }
    struct HubRow: Equatable, Identifiable {
        let id: UUID
        let host: String
        let accountCount: Int
        let isDuplicate: Bool
    }
    struct NoteRow: Equatable, Identifiable {
        var id: String { title }
        let title: String
        let reason: String
    }

    var accounts: [AccountRow]
    var hubs: [HubRow]
    /// The accounts in the order OpenUsage's Priority tab saved, or nil when that order won't carry.
    var priorityOrder: [AccountRow]?
    var settings: [OpenUsageSettingRow]
    /// True when OpenUsage has a proxy config and Cairn has none of its own yet.
    var offersProxyCopy: Bool
    /// Entries this build can't read, and what Cairn can't import at all, each with the reason.
    var notImported: [NoteRow]

    /// The providers the accounts belong to, in the order they first appear.
    var providerNames: [String] {
        accounts.map(\.kind.displayName).reduce(into: []) { names, name in
            if !names.contains(name) { names.append(name) }
        }
    }

    var isEmpty: Bool {
        accounts.isEmpty && hubs.isEmpty && priorityOrder == nil && settings.isEmpty && !offersProxyCopy
    }

    static let alreadyInCairn = "Already in Cairn"

    /// What can never come over, whatever OpenUsage saved.
    static let cannotImport: [NoteRow] = [
        .init(
            title: "Menu Bar Icon Style",
            reason: "OpenUsage has no Icon Style setting, so Cairn keeps its current style."
        ),
        .init(
            title: "Refresh Interval",
            reason: "Both apps refresh every 5 minutes. It isn’t a saved setting, so there is nothing to import."
        ),
        .init(
            title: "Launch at Login",
            reason: "macOS keeps this for each app separately. Turn it on in Cairn’s General settings if you want it."
        ),
    ]

    static let keepsCairnLayout = NoteRow(
        title: "Priority Order",
        reason: "Cairn already has its own order, pins, and hidden metrics, so it keeps them."
    )
}

/// Builds the preview from OpenUsage's saved data and what Cairn already has. Never opens either
/// app's Keychain.
struct OpenUsageImportPreviewer {
    let source: OpenUsageSource
    /// Where a copied proxy config would land, under `.cairn/config.json`.
    let cairnHome: URL
    let cairnAccounts: [Account]
    let cairnHubs: [CLIProxyHub]
    /// Whether Cairn already saved a layout, which an import never replaces.
    let cairnHasLayout: Bool

    func make() -> OpenUsageImportPreview {
        let saved = OpenUsageSavedData(defaults: source.defaults)
        var accounts = saved.directAccounts.map { account in
            OpenUsageImportPreview.AccountRow(
                id: account.cardID,
                kind: account.kind,
                label: account.label,
                note: isKnownDuplicate(account) ? OpenUsageImportPreview.alreadyInCairn : nil
            )
        }
        accounts += saved.legacyKeyKinds(in: source).map { kind in
            OpenUsageImportPreview.AccountRow(
                id: "legacy.\(kind.rawValue)", kind: kind, label: "\(kind.displayName) Account", note: "From OpenUsage 0.7"
            )
        }
        let hubAccountCounts = Dictionary(grouping: saved.accounts.compactMap(\.hub?.hubID), by: { $0 }).mapValues(\.count)
        let hubs = saved.hubs.map { hub in
            OpenUsageImportPreview.HubRow(
                id: hub.id,
                host: hub.host,
                accountCount: hubAccountCounts[hub.id] ?? 0,
                isDuplicate: cairnHubs.contains { $0.id == hub.id || $0.url == hub.url }
            )
        }
        var notImported = unreadableRows(saved.entries)
        let order = priorityOrder(saved)
        if order == nil, source.defaults.data(forKey: OpenUsageImport.layoutKey) != nil, cairnHasLayout {
            notImported.append(OpenUsageImportPreview.keepsCairnLayout)
        }
        return OpenUsageImportPreview(
            accounts: accounts,
            hubs: hubs,
            priorityOrder: order,
            settings: source.defaults.importableSettings,
            offersProxyCopy: offersProxyCopy(),
            notImported: notImported + OpenUsageImportPreview.cannotImport
        )
    }

    private func unreadableRows(_ entries: [OpenUsageSavedData.Entry]) -> [OpenUsageImportPreview.NoteRow] {
        entries.filter { $0.account == nil }.map { OpenUsageEntryNote.make(rawKind: $0.rawKind, label: $0.label) }
    }

    /// An account Cairn already has by organization, which needs no Keychain to see. A sign-in match
    /// only shows once the import reads the sign-in.
    private func isKnownDuplicate(_ account: Account) -> Bool {
        guard let organization = account.organization else { return false }
        return cairnAccounts.contains {
            $0.kind == account.kind && $0.hub == nil && $0.organization?.caseInsensitiveCompare(organization) == .orderedSame
        }
    }

    /// The accounts in the order the saved layout puts them: OpenUsage 0.8's, or the order 0.7.x had
    /// its providers in. Only the accounts the import adds itself carry a place.
    private func priorityOrder(_ saved: OpenUsageSavedData) -> [OpenUsageImportPreview.AccountRow]? {
        let byCardID = Dictionary(saved.directAccounts.map { ($0.cardID, $0) }, uniquingKeysWith: { first, _ in first })
        let rows: [OpenUsageImportPreview.AccountRow]
        if let data = source.defaults.data(forKey: OpenUsageImport.layoutKey) {
            guard !cairnHasLayout, let order = (try? JSONDecoder().decode(LayoutState.self, from: data))?.providerOrder else { return nil }
            rows = order.compactMap { byCardID[$0] }.map { .init(id: $0.cardID, kind: $0.kind, label: $0.label, note: nil) }
        } else if OpenUsageLayoutKeys.hasLegacy(in: source.defaults) {
            let enabled = source.defaults.stringArray(forKey: OpenUsageLayoutKeys.enabledProviders)
            let order = source.defaults.stringArray(forKey: "openusage.layout.v1.providerOrder") ?? enabled ?? []
            var kinds: [ProviderKind] = []
            for id in order where enabled?.contains(id) ?? true {
                guard let kind = ProviderKind(rawValue: String(id.prefix { $0 != "@" })), !kinds.contains(kind),
                      saved.directAccounts.contains(where: { $0.kind == kind }) else { continue }
                kinds.append(kind)
            }
            rows = kinds.map { .init(id: "legacy.\($0.rawValue)", kind: $0, label: $0.displayName, note: nil) }
        } else {
            return nil
        }
        return rows.isEmpty ? nil : rows
    }

    private func offersProxyCopy() -> Bool {
        let files = FileManager.default
        return files.fileExists(atPath: source.home.appending(path: OpenUsageImport.configFile).path())
            && !files.fileExists(atPath: cairnHome.appending(path: OpenUsageImport.cairnConfigFile).path())
    }
}

/// Why an OpenUsage account entry this build can't decode stays behind.
enum OpenUsageEntryNote {
    static func make(rawKind: String?, label: String?) -> OpenUsageImportPreview.NoteRow {
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = trimmed.isEmpty ? "An OpenUsage Account" : trimmed
        if let rawKind, ProviderKind(rawValue: rawKind) == nil {
            return .init(title: title, reason: "This version of Cairn doesn’t support its provider yet.")
        }
        return .init(title: title, reason: "Cairn can’t read how OpenUsage saved this account.")
    }
}
