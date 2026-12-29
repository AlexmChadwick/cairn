import Foundation

/// A sign-in imported from a provider that rotates refresh tokens. Only its identity comes over, so
/// Cairn and OpenUsage never renew from one token family, and it waits for Sign In Again.
enum OpenUsageImportedSignIn {
    static let markerKey = "openusage_import_sign_in_again"
    static let message = "Sign in again so Cairn and OpenUsage don’t share a login."

    static func needsSignInAgain(_ credential: AccountCredential) -> Bool {
        if case .oauth(let tokens) = credential { tokens.extras[markerKey] != nil } else { false }
    }
}

/// Copies OpenUsage's saved accounts, hubs, settings, and layout into Cairn. It runs through
/// `AccountStore`'s own API, so the live app stays in step, skips what Cairn already has by the same
/// identity rules a sign-in uses, and writes nothing back to OpenUsage: no defaults, no files, no
/// Keychain items.
///
/// The import runs in two steps: `secretRequest` and `OpenUsageSecretReader` read the Keychain items
/// it needs, off the main actor in the app, and `apply` adds what they hold. `run` does both in one go.
@MainActor
struct OpenUsageImportRunner {
    let source: OpenUsageSource
    let cairnDefaults: UserDefaults
    /// Where the copied proxy config lands, under `.cairn/config.json`.
    let cairnHome: URL
    let copyProxyConfig: Bool
    /// How the 0.7.x key files are opened. Only the import has one; the source and preview do not.
    let keyReader: any OpenUsageKeyReading
    /// Where the import's log lines go: counts, card ids, and hosts only, never a secret.
    let log: (String) -> Void
    fileprivate let saved: OpenUsageSavedData

    init(
        source: OpenUsageSource,
        cairnDefaults: UserDefaults,
        cairnHome: URL = .homeDirectory,
        copyProxyConfig: Bool = true,
        keyReader: any OpenUsageKeyReading = LiveOpenUsageKeyReader(),
        log: @escaping (String) -> Void = { AppLog.notice(.config, $0) }
    ) {
        self.source = source
        self.cairnDefaults = cairnDefaults
        self.cairnHome = cairnHome
        self.copyProxyConfig = copyProxyConfig
        self.keyReader = keyReader
        self.log = log
        saved = OpenUsageSavedData(defaults: source.defaults)
    }

    /// The Keychain items to read: each directly added account's sign-in and each hub's management
    /// key, leaving out whatever Cairn can already tell it has, so it never asks for those.
    func secretRequest(store: AccountStore) -> OpenUsageSecretRequest {
        OpenUsageSecretRequest(
            accountIDs: saved.directAccounts.filter { Self.organizationMatch(for: $0, in: store) == nil }.map(\.id),
            hubIDs: saved.hubs.filter { Self.connectable($0, in: store) }.map(\.id)
        )
    }

    /// Reads and applies in one go, on the calling actor.
    func run(store: AccountStore) -> OpenUsageImportResult {
        apply(OpenUsageSecretReader(keychain: source.keychain).read(secretRequest(store: store)), store: store)
    }

    /// Adds what the Keychain reads returned and records the import in Cairn's own defaults.
    func apply(_ secrets: OpenUsageSecrets, store: AccountStore) -> OpenUsageImportResult {
        var pass = ImportPass(runner: self, secrets: secrets, store: store)
        pass.run()
        cairnDefaults.set(true, forKey: OpenUsageImport.completedKey)
        let result = pass.result
        log("OpenUsage import: \(result.importedAccounts.count) accounts, \(result.connectedHubs.count) hubs, "
            + "\(result.settingsCopied.count) settings, \(result.alreadyInCairn.count) already in Cairn, "
            + "\(result.failed.count) failed, layout \(result.layoutCarried ? "carried" : "not carried")")
        return result
    }

    fileprivate static func organizationMatch(for account: Account, in store: AccountStore) -> Account? {
        guard let organization = account.organization else { return nil }
        return store.accounts.first {
            $0.kind == account.kind && $0.hub == nil && $0.organization?.caseInsensitiveCompare(organization) == .orderedSame
        }
    }

    fileprivate static func connectable(_ hub: CLIProxyHub, in store: AccountStore) -> Bool {
        CLIProxyHub.isEnabled && CLIProxyHub.allowsKey(at: hub.url) && hubMatch(for: hub, in: store) == nil
    }

    fileprivate static func hubMatch(for hub: CLIProxyHub, in store: AccountStore) -> CLIProxyHub? {
        store.hubs.first { $0.id == hub.id || $0.url == hub.url }
    }

    /// Whether the provider rotates refresh tokens, so a copied one would be spent by whichever app
    /// renews first and log the other out. Kiro rotates them only for its Google and GitHub sign-ins.
    static func hasRotatingRefreshTokens(_ kind: ProviderKind, extras: [String: String]) -> Bool {
        switch kind {
        case .claude, .codex, .grok: true
        case .kiro: extras[KiroLogin.identityProviderKey] != KiroSignIn.builderID.rawValue
        case .cursor, .antigravity, .copilot, .devin, .kagi, .muse, .ollama, .opencodeGo, .openrouter, .zai, .mistral: false
        }
    }

    /// The credential as Cairn would save it from a sign-in, or nil when it isn't one. A Kagi session
    /// goes through the same parser a pasted Session Link does.
    static func validated(_ credential: AccountCredential, for kind: ProviderKind) -> AccountCredential? {
        switch credential {
        case .apiKey(let key):
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if kind == .kagi { return KagiSessionToken.parse(trimmed).map(AccountCredential.apiKey) }
            return trimmed.isEmpty ? nil : .apiKey(trimmed)
        case .oauth(let tokens):
            guard kind != .kagi, !tokens.accessToken.isEmpty else { return nil }
            guard hasRotatingRefreshTokens(kind, extras: tokens.extras) else { return credential }
            // Only the account's identity comes over: no token OpenUsage still renews with.
            var extras = tokens.extras
            extras[OpenUsageImportedSignIn.markerKey] = "1"
            return .oauth(OAuthTokens(accessToken: "", extras: extras))
        }
    }
}

/// One import's running state.
@MainActor
private struct ImportPass {
    let runner: OpenUsageImportRunner
    let secrets: OpenUsageSecrets
    let store: AccountStore
    var result = OpenUsageImportResult()
    /// Each imported account's OpenUsage card id, onto its new Cairn card id, so the carried layout
    /// keeps pointing at the accounts it was saved for.
    private var cardIDRemap: [String: String] = [:]

    init(runner: OpenUsageImportRunner, secrets: OpenUsageSecrets, store: AccountStore) {
        self.runner = runner
        self.secrets = secrets
        self.store = store
    }

    private var defaults: OpenUsageDefaults { runner.source.defaults }

    mutating func run() {
        // Read before any account is added: each add makes `LayoutStore` save a layout of its own.
        let hadSavedLayout = runner.cairnDefaults.data(forKey: LayoutPersistence.key) != nil
        let savedLayout = defaults.data(forKey: OpenUsageImport.layoutKey)
        // A new account seeds itself from the 0.7.x keys as it is added, so they go first.
        if savedLayout == nil, secrets.accounts.values.contains(where: { if case .found = $0 { true } else { false } }) {
            carryLegacyLayout()
        }
        var hubAccounts: [UUID: [Account]] = [:]
        for entry in runner.saved.entries {
            guard let account = entry.account else {
                let note = OpenUsageEntryNote.make(rawKind: entry.rawKind, label: entry.label)
                result.notImported.append(.init(title: note.title, detail: note.reason))
                continue
            }
            if let hubID = account.hub?.hubID {
                hubAccounts[hubID, default: []].append(account)
            } else {
                importAccount(account)
            }
        }
        for hub in runner.saved.hubs {
            importHub(hub, accounts: hubAccounts[hub.id] ?? [])
        }
        let orphans = hubAccounts.filter { id, _ in !runner.saved.hubs.contains { $0.id == id } }.values.joined()
        for account in orphans {
            result.notImported.append(item(account, detail: "Its CLIProxyAPI hub isn’t among the hubs OpenUsage saved."))
        }
        importLegacyKeys()
        result.settingsCopied = defaults.copySettings(into: runner.cairnDefaults)
        if let savedLayout { carryLayout(savedLayout, hadSavedLayout: hadSavedLayout) }
        copyProxyConfig()
        result.notImported += OpenUsageImportPreview.cannotImport.map { OpenUsageImportResult.Item(title: $0.title, detail: $0.reason) }
    }

    // MARK: Accounts

    private mutating func importAccount(_ account: Account) {
        if let match = OpenUsageImportRunner.organizationMatch(for: account, in: store) {
            return result.alreadyInCairn.append(item(match))
        }
        guard let secret = secrets.accounts[account.id] else {
            return result.notImported.append(item(account, detail: "Cairn didn’t read its sign-in this time. Import again to bring it over."))
        }
        let credential: AccountCredential
        switch secret {
        case .missing:
            return result.notImported.append(item(account, detail: "OpenUsage has no saved sign-in for it. Add it in Cairn from Accounts."))
        case .failed(let failure):
            return fail(account, failure.reason(for: "sign-in"))
        case .found(let found):
            guard let valid = OpenUsageImportRunner.validated(found, for: account.kind) else {
                return fail(account, account.kind == .kagi
                    ? "Cairn accepts only a Kagi Session Link or its token. Paste yours in Accounts."
                    : OpenUsageReadFailure.unreadable.reason(for: "sign-in"))
            }
            credential = valid
        }
        do {
            if let match = try duplicate(of: credential, kind: account.kind, organization: account.organization) {
                return result.alreadyInCairn.append(item(match))
            }
        } catch {
            return fail(account, error.localizedDescription)
        }
        guard let added = add(account.kind, label: account.label, organization: account.organization, domain: account.domain, credential: credential) else {
            return fail(account, "Cairn couldn’t save this sign-in in its Keychain.")
        }
        cardIDRemap[account.cardID] = added.cardID
        let detail = OpenUsageImportedSignIn.needsSignInAgain(credential) ? OpenUsageImportedSignIn.message : nil
        result.importedAccounts.append(item(added, detail: detail))
    }

    /// The Cairn account `AccountStore.checkForDuplicate` says this sign-in already is, or nil when it is
    /// new. Throws when the check itself can't tell, with the store's own message.
    private func duplicate(of credential: AccountCredential, kind: ProviderKind, organization: String?) throws -> Account? {
        do {
            try store.checkForDuplicate(credential, kind: kind, organization: organization)
            return nil
        } catch {
            let identity = credential.identity
            let match = store.accounts.first { other in
                guard other.kind == kind, other.hub == nil else { return false }
                if let organization { return other.organization?.caseInsensitiveCompare(organization) == .orderedSame }
                guard other.organization == nil, let identity else { return false }
                return (try? store.credential(for: other.id))?.identity == identity
            }
            guard let match else { throw error }
            return match
        }
    }

    private func add(_ kind: ProviderKind, label: String, organization: String? = nil, domain: String? = nil, credential: AccountCredential) -> Account? {
        let added = store.add(kind: kind, label: label, organization: organization, domain: domain, credential: credential)
        return store.accounts.contains { $0.id == added.id } ? added : nil
    }

    /// The OpenRouter and Z.ai keys 0.7.x saved in OpenUsage's config folder that 0.8 never took.
    private mutating func importLegacyKeys() {
        for kind in runner.saved.legacyKeyKinds(in: runner.source) {
            let key = runner.keyReader.key(at: OpenUsageSavedData.keyFile(kind, in: runner.source))
            let title = "\(kind.displayName) Account"
            guard let key else {
                result.notImported.append(.init(icon: kind.rawValue, title: title, detail: OpenUsageImportResult.noLegacyKey))
                runner.log("OpenUsage import: \(kind.rawValue) 0.7.x key file has no usable key, not imported")
                continue
            }
            let credential = AccountCredential.apiKey(key)
            do {
                if let match = try duplicate(of: credential, kind: kind, organization: nil) {
                    result.alreadyInCairn.append(item(match))
                    continue
                }
            } catch {
                failItem(.init(icon: kind.rawValue, title: title, detail: error.localizedDescription), logID: "\(kind.rawValue) 0.7.x key")
                continue
            }
            guard let added = add(kind, label: kind.displayName, credential: credential) else {
                failItem(.init(icon: kind.rawValue, title: title, detail: "Cairn couldn’t save the key in its Keychain."), logID: "\(kind.rawValue) 0.7.x key")
                continue
            }
            result.importedAccounts.append(item(added, detail: "From OpenUsage 0.7"))
        }
    }

    // MARK: Hubs

    private mutating func importHub(_ hub: CLIProxyHub, accounts: [Account]) {
        let title = "CLIProxyAPI Hub at \(hub.host)"
        let hubItem = { (detail: String?) in OpenUsageImportResult.Item(icon: CLIProxyHub.markID, title: title, detail: detail) }
        if OpenUsageImportRunner.hubMatch(for: hub, in: store) != nil {
            return result.alreadyInCairn.append(hubItem(nil))
        }
        guard CLIProxyHub.isEnabled else { return result.notImported.append(hubItem(CLIProxyHub.offMessage)) }
        guard CLIProxyHub.allowsKey(at: hub.url) else {
            return result.notImported.append(hubItem("Cairn sends a hub’s management key only over https, or over http on this Mac or your local network."))
        }
        let key: HubKey
        switch secrets.hubs[hub.id] {
        case nil:
            return result.notImported.append(hubItem("Cairn didn’t read its management key this time. Import again to bring it over."))
        case .missing?:
            return result.notImported.append(hubItem("OpenUsage has no saved management key for it. Connect it in Cairn from Accounts."))
        case .failed(let failure)?:
            return failItem(hubItem(failure.reason(for: "management key")), logID: hub.host)
        case .found(let found)?:
            guard found.url == hub.url else {
                return failItem(hubItem("OpenUsage saved its management key for another address, so Cairn won’t send it there."), logID: hub.host)
            }
            guard !found.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return failItem(hubItem(OpenUsageReadFailure.unreadable.reason(for: "management key")), logID: hub.host)
            }
            key = found
        }
        do {
            try store.addHub(hub, key: key.key)
        } catch {
            return failItem(hubItem("Cairn couldn’t save its management key in its Keychain."), logID: hub.host)
        }
        let follow: String? = switch accounts.count {
        case 0: nil
        case 1: "Its account appears after the hub refreshes"
        default: "Its \(accounts.count) accounts appear after the hub refreshes"
        }
        result.connectedHubs.append(hubItem(follow))
    }

    // MARK: Layout and files

    /// OpenUsage 0.8's layout under Cairn's key, its card ids rewritten onto the accounts as imported.
    /// A layout Cairn already saved is never replaced.
    private mutating func carryLayout(_ data: Data, hadSavedLayout: Bool) {
        guard !hadSavedLayout else {
            let note = OpenUsageImportPreview.keepsCairnLayout
            return result.notImported.append(.init(title: note.title, detail: note.reason))
        }
        guard !cardIDRemap.isEmpty else { return }
        guard let state = try? JSONDecoder().decode(LayoutState.self, from: data),
              let carried = try? JSONEncoder().encode(remapped(state)) else {
            return result.notImported.append(.init(title: "Priority Order", detail: "Cairn can’t read the layout OpenUsage saved."))
        }
        runner.cairnDefaults.set(carried, forKey: LayoutPersistence.key)
        result.layoutCarried = true
    }

    /// The 0.7.x leftovers, under Cairn's names, wherever Cairn has none of its own.
    private mutating func carryLegacyLayout() {
        for (from, to) in OpenUsageLayoutKeys.legacy {
            guard let value = defaults.object(forKey: from), runner.cairnDefaults.object(forKey: to) == nil else { continue }
            runner.cairnDefaults.set(value, forKey: to)
            result.layoutCarried = true
        }
    }

    private func remapped(_ state: LayoutState) -> LayoutState {
        var carried = state
        carried.hiddenMetricIDs = Set(state.hiddenMetricIDs.map(remap))
        carried.priorityPinIDs = Set(state.priorityPinIDs.map(remap))
        carried.providerOrder = state.providerOrder.map(remap)
        carried.metricOrderByProvider = Dictionary(
            state.metricOrderByProvider.map { (remap($0.key), $0.value.map(remap)) },
            uniquingKeysWith: { first, _ in first }
        )
        carried.seededProviderIDs = Set(state.seededProviderIDs.map(remap))
        return carried
    }

    /// A card id becomes its account's new one, and a metric id's card part follows it. An id the
    /// import didn't add stays as it is, for `LayoutStore` to drop as it does any unknown id.
    private func remap(_ id: String) -> String {
        let card = String(id.prefix { $0 != "." })
        guard let new = cardIDRemap[card] else { return id }
        return new + id.dropFirst(card.count)
    }

    /// Copies OpenUsage's proxy config to where Cairn reads its own, once it parses, and never over
    /// one Cairn already has. The copy keeps the file's permissions, since it can hold a password.
    private mutating func copyProxyConfig() {
        guard runner.copyProxyConfig else { return }
        let files = FileManager.default
        let origin = runner.source.home.appending(path: OpenUsageImport.configFile)
        let destination = runner.cairnHome.appending(path: OpenUsageImport.cairnConfigFile)
        guard files.fileExists(atPath: origin.path()), !files.fileExists(atPath: destination.path()) else { return }
        let title = "Proxy Settings"
        do {
            _ = try ProxyConfig.parse(Data(contentsOf: origin))
        } catch {
            return failItem(.init(title: title, detail: "Cairn can’t read OpenUsage’s proxy config, so it wasn’t copied."), logID: "proxy config")
        }
        do {
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: origin, to: destination)
            result.proxyConfigCopied = true
        } catch {
            failItem(.init(title: title, detail: "Cairn couldn’t copy OpenUsage’s proxy config."), logID: "proxy config")
        }
    }

    // MARK: Rows

    private func item(_ account: Account, detail: String? = nil) -> OpenUsageImportResult.Item {
        .init(icon: account.kind.rawValue, title: OpenUsageImportResult.name(account), detail: detail)
    }

    private mutating func fail(_ account: Account, _ reason: String) {
        failItem(item(account, detail: reason), logID: account.cardID)
    }

    /// Records the failure and logs it by id, with Cairn's own reason only.
    private mutating func failItem(_ item: OpenUsageImportResult.Item, logID: String) {
        result.failed.append(item)
        runner.log("OpenUsage import: \(logID) not imported: \(item.detail ?? "")")
    }
}

extension OpenUsageImportResult {
    /// An account's name with its provider, unless the name already says it.
    static func name(_ account: Account) -> String {
        account.label.localizedCaseInsensitiveContains(account.kind.displayName)
            ? account.label
            : "\(account.label) (\(account.kind.displayName))"
    }
}
