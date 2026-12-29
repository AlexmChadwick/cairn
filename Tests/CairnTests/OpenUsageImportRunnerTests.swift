import Security
import XCTest
@testable import Cairn

@MainActor
final class OpenUsageImportRunnerTests: XCTestCase {
    private var logLines: [String] = []

    private func runner(
        _ source: OpenUsageSource,
        cairnDefaults: UserDefaults,
        cairnHome: URL? = nil,
        copyProxyConfig: Bool = true
    ) throws -> OpenUsageImportRunner {
        OpenUsageImportRunner(
            source: source,
            cairnDefaults: cairnDefaults,
            cairnHome: try cairnHome ?? makeFixtureHome(),
            copyProxyConfig: copyProxyConfig,
            log: { [weak self] in self?.logLines.append($0) }
        )
    }

    // MARK: Accounts

    func testImportsAccountsInTheOrderOpenUsageAddedThemWithTheirSignIns() throws {
        let claude = Account(kind: .claude, label: "Work", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let zai = Account(kind: .zai, label: "Z.ai Account", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let keychain = FixtureKeychain(accounts: [claude.id: Self.fakeOAuth(identity: "fake-claude-identity"), zai.id: .apiKey("fake-zai-key")])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [zai, claude]), home: try makeFixtureHome(), keychain: keychain)
        let (store, vault, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.accounts.map(\.kind), [.claude, .zai], "the earlier-added account goes first")
        XCTAssertEqual(store.accounts.map(\.label), ["Work", "Z.ai Account"])
        XCTAssertFalse(store.accounts.contains { $0.id == claude.id || $0.id == zai.id }, "Cairn gives each account its own id")
        XCTAssertEqual(try vault.load(store.accounts[0].id)?.identity, "fake-claude-identity")
        XCTAssertEqual(try vault.load(store.accounts[1].id), .apiKey("fake-zai-key"))
        XCTAssertEqual(result.importedAccounts.map(\.title), ["Work (Claude)", "Z.ai Account"])
        XCTAssertEqual(result.importedAccounts[0].detail, OpenUsageImportedSignIn.message)
        XCTAssertNil(result.importedAccounts[1].detail)
        XCTAssertTrue(result.alreadyInCairn.isEmpty && result.failed.isEmpty)
        XCTAssertEqual(keychain.accountReads, [claude.id, zai.id])
        XCTAssertTrue(cairn.bool(forKey: OpenUsageImport.completedKey))
        XCTAssertFalse(cairn.bool(forKey: OpenUsageImport.dismissedKey), "only the prompt records an answer")
    }

    func testSkipsWhatCairnAlreadyHasByTheStoresOwnIdentityRules() throws {
        let org = Account(kind: .copilot, label: "Org Billing", organization: "acme")
        let sameSignIn = Account(kind: .claude, label: "Other Claude")
        let sameKey = Account(kind: .openrouter, label: "Router")
        let keychain = FixtureKeychain(accounts: [
            org.id: .apiKey("fake-org-token"),
            sameSignIn.id: Self.fakeOAuth(identity: "fake-same-identity"),
            sameKey.id: .apiKey("fake-or-key"),
        ])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [org, sameSignIn, sameKey]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        let existingOrg = store.add(kind: .copilot, label: "Existing Org", organization: "ACME", credential: .apiKey("fake-existing-org"))
        let existingClaude = store.add(kind: .claude, label: "Existing Claude", credential: Self.fakeOAuth(identity: "fake-same-identity"))
        let existingKey = store.add(kind: .openrouter, label: "Existing Router", credential: .apiKey("fake-or-key"))

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.accounts.map(\.id), [existingOrg.id, existingClaude.id, existingKey.id], "nothing new was added")
        XCTAssertEqual(result.alreadyInCairn.map(\.title), ["Existing Org (Copilot)", "Existing Claude", "Existing Router (OpenRouter)"])
        XCTAssertFalse(keychain.accountReads.contains(org.id), "an organization Cairn has needs no Keychain read")
        XCTAssertFalse(result.importedAnything)
        XCTAssertEqual(result.title, "Nothing New to Import")
        XCTAssertEqual(result.message, "3 accounts were already in Cairn.")
    }

    func testAnOAuthSignInWithoutAnIdentityImportsAsASignInWould() throws {
        let claude = Account(kind: .claude, label: "Second")
        let keychain = FixtureKeychain(accounts: [claude.id: Self.fakeOAuth(identity: nil)])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        store.add(kind: .claude, label: "First", credential: Self.fakeOAuth(identity: "fake-first"))

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.accounts.map(\.label), ["First", "Second"], "AccountStore.checkForDuplicate lets it through")
        XCTAssertEqual(result.importedAccounts.count, 1)
    }

    func testAnAccountWithNoSavedSignInIsNotImportedAndSaysWhy() throws {
        let claude = Account(kind: .claude, label: "Work")
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude]), home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertEqual(result.notImported.first?.title, "Work (Claude)")
        XCTAssertEqual(result.notImported.first?.detail, "OpenUsage has no saved sign-in for it. Add it in Cairn from Accounts.")
        XCTAssertTrue(result.failed.isEmpty, "a missing sign-in is not a failure")
    }

    func testOnceTheUserDeniesOneItemTheRestArentAskedFor() throws {
        let first = Account(kind: .claude, label: "First", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let second = Account(kind: .cursor, label: "Second", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let hub = CLIProxyHub(url: URL(string: "https://hub.example.com")!)
        let keychain = FixtureKeychain(
            accounts: [second.id: .apiKey("fake-cursor")],
            hubs: [hub.id: HubKey(key: "fake-mgmt", url: hub.url)]
        )
        keychain.failAccountRead(first.id, with: KeychainVaultError.status(errSecUserCanceled))
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [first, second], hubs: [hub]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(keychain.accountReads, [first.id], "macOS isn't asked again after a Deny")
        XCTAssertTrue(keychain.hubReads.isEmpty)
        XCTAssertTrue(store.accounts.isEmpty && store.hubs.isEmpty)
        XCTAssertEqual(result.failed.map(\.title), ["First (Claude)", "Second (Cursor)", "CLIProxyAPI Hub at hub.example.com"])
        XCTAssertEqual(result.failed[0].detail, OpenUsageReadFailure.denied.reason(for: "sign-in"))
        XCTAssertEqual(result.failed[1].detail, OpenUsageReadFailure.notAskedAfterDenial.reason(for: "sign-in"))
        XCTAssertEqual(result.title, "Nothing Imported")
    }

    func testKeychainFailuresMapToFriendlyReasons() {
        XCTAssertEqual(OpenUsageSecretReader.failure(for: KeychainVaultError.status(errSecUserCanceled)), .denied)
        XCTAssertEqual(OpenUsageSecretReader.failure(for: KeychainVaultError.status(errSecAuthFailed)), .denied)
        if case .keychain = OpenUsageSecretReader.failure(for: KeychainVaultError.status(errSecInteractionNotAllowed)) {} else {
            XCTFail("any other status is a Keychain error")
        }
        XCTAssertEqual(OpenUsageSecretReader.failure(for: OpenUsageFixtureError(message: "fake")), .keychain(nil))
    }

    func testAnUnreadableOrBlankItemFailsWithoutRepeatingIt() throws {
        let garbled = Account(kind: .claude, label: "Garbled", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let blank = Account(kind: .ollama, label: "Blank", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let thrown = Account(kind: .grok, label: "Thrown", addedAt: Date(timeIntervalSinceReferenceDate: 3))
        let keychain = FixtureKeychain(accounts: [blank.id: .apiKey("   ")])
        keychain.setRawAccountItem(Data("Bearer fake-bearer-in-a-bad-item".utf8), for: garbled.id)
        keychain.failAccountRead(thrown.id, with: OpenUsageFixtureError(message: "token=fake-token-in-an-error"))
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [garbled, blank, thrown]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertEqual(result.failed.map(\.detail), [
            "Cairn can’t read the sign-in OpenUsage saved.",
            "Cairn can’t read the sign-in OpenUsage saved.",
            "The Keychain couldn’t read this sign-in.",
        ])
        assertNoSecrets(in: result, ["fake-bearer-in-a-bad-item", "fake-token-in-an-error"])
    }

    func testAKagiSessionGoesThroughTheSessionLinkParser() throws {
        let link = Account(kind: .kagi, label: "Link", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let offSite = Account(kind: .kagi, label: "Off Site", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let keychain = FixtureKeychain(accounts: [
            link.id: .apiKey("https://kagi.com/search?token=fake-kagi-session"),
            offSite.id: .apiKey("https://kagi.com.example.net/search?token=fake-lookalike"),
        ])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [link, offSite]), home: try makeFixtureHome(), keychain: keychain)
        let (store, vault, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.accounts.map(\.label), ["Link"])
        XCTAssertEqual(try vault.load(store.accounts[0].id), .apiKey("fake-kagi-session"), "only the bare token is stored")
        XCTAssertEqual(result.failed.map(\.title), ["Off Site (Kagi)"])
        assertNoSecrets(in: result, ["fake-kagi-session", "fake-lookalike"])
    }

    func testAFailingKeychainSaveFailsThatAccount() throws {
        let claude = Account(kind: .claude, label: "Work")
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-claude")])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude]), home: try makeFixtureHome(), keychain: keychain)
        let cairn = isolatedDefaults()
        let failing = FailingVault()
        failing.saveError.value = OpenUsageFixtureError(message: "a busy Keychain")
        let store = AccountStore(defaults: cairn, vault: failing, hubKeys: InMemoryHubKeyVault())

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertEqual(result.failed.first?.detail, "Cairn couldn’t save this sign-in in its Keychain.")
    }

    func testAnUnreadableEntryStaysBehindWithItsReason() throws {
        let later = #"{"id":"F00DF00D-0000-4000-8000-000000000000","kind":"future-provider","label":"Later","addedAt":0}"#
        let source = OpenUsageSource.fixture([OpenUsageImport.accountsKey: Data("[\(later)]".utf8)], home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertEqual(result.notImported.first?.title, "Later")
        XCTAssertEqual(result.notImported.map(\.title).suffix(3), ["Menu Bar Icon Style", "Refresh Interval", "Launch at Login"])
    }

    // MARK: Hubs

    func testConnectsAHubWithItsKeyAndLetsItsAccountsFollow() throws {
        let hub = CLIProxyHub(url: URL(string: "http://mini.local:8317")!)
        let login = HubLogin(id: "a", authIndex: "index-a", provider: "claude", label: "Hub", isOAuth: true, isDisabled: false, chatGPTAccountID: nil)
        let onHub = Account(kind: .claude, label: "Hub Login", hub: try XCTUnwrap(HubLink(hub: hub, login: login)))
        let keychain = FixtureKeychain(hubs: [hub.id: HubKey(key: "fake-mgmt", url: hub.url)])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [onHub], hubs: [hub]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.hubs, [hub])
        XCTAssertEqual(try store.hubKeys.load(hub.id), HubKey(key: "fake-mgmt", url: hub.url))
        XCTAssertTrue(store.accounts.isEmpty, "a hub's accounts arrive with its first refresh")
        XCTAssertTrue(keychain.accountReads.isEmpty, "a hub account's sign-in lives on the hub")
        XCTAssertEqual(result.connectedHubs.map(\.title), ["CLIProxyAPI Hub at mini.local:8317"])
        XCTAssertEqual(result.connectedHubs.first?.detail, "Its account appears after the hub refreshes")
    }

    func testLeavesHubsCairnHasCantReachSafelyOrHasNoKeyFor() throws {
        let known = CLIProxyHub(url: URL(string: "https://known.example.com")!)
        let publicHTTP = CLIProxyHub(url: URL(string: "http://hub.example.com")!)
        let keyless = CLIProxyHub(url: URL(string: "https://keyless.example.com")!)
        let moved = CLIProxyHub(url: URL(string: "https://moved.example.com")!)
        let keychain = FixtureKeychain(hubs: [
            publicHTTP.id: HubKey(key: "fake-mgmt", url: publicHTTP.url),
            moved.id: HubKey(key: "fake-mgmt", url: URL(string: "https://elsewhere.example.com")!),
        ])
        let source = OpenUsageSource.fixture(try openUsageValues(hubs: [known, publicHTTP, keyless, moved]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        try store.addHub(CLIProxyHub(url: known.url), key: "fake-existing")

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.hubs.map(\.url), [known.url])
        XCTAssertEqual(keychain.hubReads, [keyless.id, moved.id], "a known hub or an unsafe address is never asked for")
        XCTAssertEqual(result.alreadyInCairn.map(\.title), ["CLIProxyAPI Hub at known.example.com"])
        XCTAssertEqual(result.notImported.prefix(2).map(\.title), ["CLIProxyAPI Hub at hub.example.com", "CLIProxyAPI Hub at keyless.example.com"])
        XCTAssertEqual(result.failed.map(\.title), ["CLIProxyAPI Hub at moved.example.com"])
        XCTAssertTrue(result.failed[0].detail?.contains("another address") == true)
        XCTAssertEqual(result.message, "1 hub was already in Cairn. 1 item couldn’t be imported.")
    }

    // MARK: Settings

    /// A level copies only when Settings could have saved it: in its own range, on a 5% step.
    func testPriorityLevelsOutsideTheirSettingsRangeStayOut() throws {
        let cases: [(warning: Int, critical: Int, copiesWarning: Bool, copiesCritical: Bool)] = [
            (3, 90, false, false),
            (75, 30, false, false),
            (42, 12, false, false),
            (70, 15, true, true),
        ]
        for level in cases {
            let source = OpenUsageSource.fixture(["priorityWarning": level.warning, "priorityCritical": level.critical], home: try makeFixtureHome())
            let (store, _, cairn) = makeCairnStore()
            _ = try runner(source, cairnDefaults: cairn).run(store: store)
            XCTAssertEqual(cairn.object(forKey: "priorityWarning") != nil, level.copiesWarning, "warning \(level.warning)")
            XCTAssertEqual(cairn.object(forKey: "priorityCritical") != nil, level.copiesCritical, "critical \(level.critical)")
        }
    }

    func testCopiesValidatedSettingsAndLeavesCairnOnlyOnesAlone() throws {
        let source = OpenUsageSource.fixture([
            "appearance": "dark",
            "timeFormat": "13h",
            "menuBarLimit": "upToOne",
            "priorityWarning": 40,
            "priorityCritical": 500,
            "hideUsageWhileScreenSharing": true,
            "menuBarStyle": "bars",
            "betaUpdatesEnabled": true,
            OpenUsageImport.schemaStampKey: 2,
            "openusage.apiKeyFiles.v1.imported": true,
        ], home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()
        cairn.set("text", forKey: "menuBarStyle")

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(cairn.string(forKey: "appearance"), "dark")
        XCTAssertNil(cairn.object(forKey: "timeFormat"), "a value Cairn doesn't know stays out")
        XCTAssertEqual(cairn.string(forKey: "menuBarLimit"), "upToOne")
        XCTAssertEqual(cairn.object(forKey: "priorityWarning") as? Int, 40)
        XCTAssertNil(cairn.object(forKey: "priorityCritical"), "an out-of-range level stays out")
        XCTAssertEqual(cairn.object(forKey: "hideUsageWhileScreenSharing") as? Bool, true)
        XCTAssertEqual(cairn.string(forKey: "menuBarStyle"), "text", "OpenUsage has no Icon Style; Cairn's stays")
        XCTAssertNil(cairn.object(forKey: "betaUpdatesEnabled"))
        XCTAssertNil(cairn.object(forKey: "cairn.settings.schemaVersion"), "the settings stamp never carries")
        XCTAssertNil(cairn.object(forKey: OpenUsageImport.schemaStampKey))
        XCTAssertNil(cairn.object(forKey: "cairn.apiKeyFiles.v1.imported"))
        XCTAssertEqual(result.settingsCopied, ["Theme", "Max Items in Menu Bar", "Warning", "Privacy Mode"])
    }

    func testRenamedKeysLandUnderTheirCairnNames() throws {
        let windows = Data(#"{"fake":{"used":1}}"#.utf8)
        let source = OpenUsageSource.fixture([
            "openusage.notifications.underTenPercent": true,
            "openusage.notifications.useItOrLoseIt": false,
            "openusage.notifications.somethingElse": true,
            "openusage.panel.height.dashboard": 700,
            "openusage.panel.height.settings": 420,
            "openusage.claudeRateLimits.v1": windows,
        ], home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()
        cairn.set(500.0, forKey: "cairn.panel.height.settings")

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(cairn.object(forKey: PaceMilestone.critical.settingKey) as? Bool, true)
        XCTAssertEqual(cairn.object(forKey: PaceMilestone.useItOrLoseIt.settingKey) as? Bool, false)
        XCTAssertNil(cairn.object(forKey: "cairn.notifications.somethingElse"), "only Cairn's four switches")
        XCTAssertEqual(cairn.double(forKey: "cairn.panel.height.dashboard"), 700)
        XCTAssertEqual(cairn.double(forKey: "cairn.panel.height.settings"), 500, "a height Cairn saved stays")
        XCTAssertEqual(cairn.data(forKey: "cairn.claudeRateLimits.v1"), windows)
        XCTAssertEqual(result.settingsCopied, ["Notifications"])
        XCTAssertFalse(cairn.dictionaryRepresentation().keys.contains { $0.hasPrefix("openusage.") }, "no OpenUsage name lands in Cairn")
    }

    // MARK: Layout

    func testCarriesTheLayoutOntoTheAccountsAsImported() throws {
        let claude = Account(kind: .claude, label: "Work", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let cursor = Account(kind: .cursor, label: "Team", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let keychain = FixtureKeychain(accounts: [claude.id: Self.fakeOAuth(identity: "fake-a"), cursor.id: .apiKey("fake-cursor")])
        let state = LayoutState(
            hiddenMetricIDs: ["\(claude.cardID).session"],
            priorityPinIDs: ["\(cursor.cardID).requests", "gone@00000000.weekly"],
            providerOrder: [cursor.cardID, claude.cardID],
            metricOrderByProvider: [cursor.cardID: ["\(cursor.cardID).requests", "\(cursor.cardID).usage"]],
            seededProviderIDs: [claude.cardID, cursor.cardID]
        )
        let values = try openUsageValues(accounts: [claude, cursor], extra: [OpenUsageImport.layoutKey: try JSONEncoder().encode(state)])
        let source = OpenUsageSource.fixture(values, home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        let newClaude = try XCTUnwrap(store.accounts.first { $0.kind == .claude }).cardID
        let newCursor = try XCTUnwrap(store.accounts.first { $0.kind == .cursor }).cardID
        let carried = try JSONDecoder().decode(LayoutState.self, from: XCTUnwrap(cairn.data(forKey: LayoutPersistence.key)))
        XCTAssertEqual(carried.providerOrder, [newCursor, newClaude])
        XCTAssertEqual(carried.hiddenMetricIDs, ["\(newClaude).session"])
        XCTAssertEqual(carried.priorityPinIDs, ["\(newCursor).requests", "gone@00000000.weekly"], "LayoutStore drops unknown ids itself")
        XCTAssertEqual(carried.metricOrderByProvider, [newCursor: ["\(newCursor).requests", "\(newCursor).usage"]])
        XCTAssertEqual(carried.seededProviderIDs, [newClaude, newCursor])
        XCTAssertTrue(result.layoutCarried)
    }

    func testNeverReplacesALayoutCairnAlreadySaved() throws {
        let claude = Account(kind: .claude, label: "Work")
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-claude")])
        let layout = try JSONEncoder().encode(LayoutState(providerOrder: [claude.cardID]))
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude], extra: [OpenUsageImport.layoutKey: layout]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        let kept = try JSONEncoder().encode(LayoutState(providerOrder: ["kept@00000000"]))
        cairn.set(kept, forKey: LayoutPersistence.key)

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(cairn.data(forKey: LayoutPersistence.key), kept)
        XCTAssertFalse(result.layoutCarried)
        XCTAssertTrue(result.notImported.contains { $0.title == "Priority Order" && $0.detail == OpenUsageImportPreview.keepsCairnLayout.reason })
    }

    func testThe07LayoutIsInPlaceBeforeTheFirstAccountIsAdded() throws {
        let claude = Account(kind: .claude, label: "Work")
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-claude")])
        let order = ["claude"]
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude], extra: [
            "openusage.layout.v1.providerOrder": try JSONEncoder().encode(order),
            OpenUsageLayoutKeys.enabledProviders: order,
        ]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        cairn.set(["kept"], forKey: "cairn.enabledProviders.v1")
        var seenAtAdd: Data?
        store.didChange = { seenAtAdd = cairn.data(forKey: "cairn.layout.v1.providerOrder") }

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(seenAtAdd, try JSONEncoder().encode(order), "LayoutStore seeds the new account from it as it is added")
        XCTAssertEqual(cairn.stringArray(forKey: "cairn.enabledProviders.v1"), ["kept"], "a key Cairn has is never replaced")
        XCTAssertTrue(result.layoutCarried)
    }

    func testThe07LayoutStaysOutWhenNoAccountComesOver() throws {
        let source = OpenUsageSource.fixture([OpenUsageLayoutKeys.enabledProviders: ["claude"]], home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertNil(cairn.object(forKey: "cairn.enabledProviders.v1"))
        XCTAssertFalse(result.layoutCarried)
    }

    // MARK: Files

    func testImportsThe07KeysOpenUsageNeverTook() throws {
        let home = try makeFixtureHome([
            ".config/openusage/openrouter.json": #"{"apiKey":"fake-or-legacy"}"#,
            ".config/openusage/zai.json": #"{"apiKey":"fake-zai-legacy"}"#,
        ])
        let source = OpenUsageSource.fixture(home: home)
        let (store, vault, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(store.accounts.map(\.kind), [.openrouter, .zai])
        XCTAssertEqual(try vault.load(store.accounts[0].id), .apiKey("fake-or-legacy"))
        XCTAssertEqual(result.importedAccounts.map(\.detail), ["From OpenUsage 0.7", "From OpenUsage 0.7"])
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".config/openusage/openrouter.json"), encoding: .utf8), #"{"apiKey":"fake-or-legacy"}"#)
        XCTAssertNil(cairn.object(forKey: APIKeyV1Files.importedKey + ".openrouter"), "Cairn's own 0.7.x import is a separate thing")
    }

    func testA07KeyFileWithNoUsableKeyIsNotImportedWithAReason() throws {
        let home = try makeFixtureHome([
            ".config/openusage/openrouter.json": "not json",
            ".config/openusage/zai.json": #"{"apiKey":"  "}"#,
        ])
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(.fixture(home: home), cairnDefaults: cairn).run(store: store)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertTrue(result.failed.isEmpty)
        let keyRows = result.notImported.filter { $0.icon != nil }
        XCTAssertEqual(keyRows.map(\.title), ["OpenRouter Account", "Z.ai Account"])
        XCTAssertEqual(keyRows.map(\.detail), Array(repeating: OpenUsageImportResult.noLegacyKey, count: 2))
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".config/openusage/zai.json"), encoding: .utf8), #"{"apiKey":"  "}"#)
    }

    func testCopiesTheProxyConfigOnlyWhenWantedAndNeverOverCairns() throws {
        let config = #"{"proxy":{"enabled":true,"url":"socks5://127.0.0.1:1080"}}"#
        let home = try makeFixtureHome([".openusage/config.json": config])
        let (store, _, cairn) = makeCairnStore()

        let declined = try runner(.fixture(home: home), cairnDefaults: cairn, cairnHome: home, copyProxyConfig: false).run(store: store)
        XCTAssertFalse(declined.proxyConfigCopied)
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".cairn/config.json").path()))

        let copied = try runner(.fixture(home: home), cairnDefaults: cairn, cairnHome: home).run(store: store)
        XCTAssertTrue(copied.proxyConfigCopied)
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".cairn/config.json"), encoding: .utf8), config)
        XCTAssertEqual(try String(contentsOf: home.appending(path: ".openusage/config.json"), encoding: .utf8), config, "OpenUsage's file is untouched")

        let ownHome = try makeFixtureHome([".openusage/config.json": config, ".cairn/config.json": "{}"])
        let kept = try runner(.fixture(home: ownHome), cairnDefaults: cairn, cairnHome: ownHome).run(store: store)
        XCTAssertFalse(kept.proxyConfigCopied)
        XCTAssertEqual(try String(contentsOf: ownHome.appending(path: ".cairn/config.json"), encoding: .utf8), "{}")
    }

    func testAProxyConfigCairnCantParseIsNotCopied() throws {
        let home = try makeFixtureHome([".openusage/config.json": "not json"])
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(.fixture(home: home), cairnDefaults: cairn, cairnHome: home).run(store: store)

        XCTAssertFalse(result.proxyConfigCopied)
        XCTAssertEqual(result.failed.map(\.title), ["Proxy Settings"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".cairn/config.json").path()))
    }

    // MARK: Logs and summary

    func testLogsCarryCountsAndIDsButNoSecrets() throws {
        let claude = Account(kind: .claude, label: "someone@example.com")
        let kagi = Account(kind: .kagi, label: "Kagi")
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("Bearer fake-bearer-value")])
        keychain.setRawAccountItem(try JSONEncoder().encode(AccountCredential.apiKey("kagi_session=fake-kagi-cookie; token=fake-token-query")), for: kagi.id)
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude, kagi]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)

        XCTAssertEqual(result.failed.map(\.title), ["Kagi"])
        XCTAssertFalse(logLines.isEmpty)
        let secrets = ["fake-bearer-value", "fake-kagi-cookie", "fake-token-query", "someone@example.com"]
        for line in logLines + logLines.map(LogRedaction.redactLogMessage) {
            for secret in secrets { XCTAssertFalse(line.contains(secret), "a log line leaked \(secret)") }
        }
        XCTAssertTrue(logLines.contains { $0.contains(kagi.cardID) }, "a failure is logged by card id")
        assertNoSecrets(in: result, Array(secrets.prefix(3)))
    }

    func testTheSummaryCountsWhatHappened() {
        var result = OpenUsageImportResult()
        XCTAssertEqual(result.title, "Nothing New to Import")
        XCTAssertEqual(result.message, "OpenUsage saved nothing Cairn can import.")

        result.importedAccounts = [.init(title: "A"), .init(title: "B")]
        result.settingsCopied = ["Theme"]
        result.alreadyInCairn = [.init(title: "C")]
        XCTAssertEqual(result.title, "Import Complete")
        XCTAssertTrue(result.message.hasPrefix("Cairn added 2 accounts and copied 1 setting."))
        XCTAssertTrue(result.message.hasSuffix("1 account was already in Cairn."))

        result.failed = [.init(title: "D"), .init(title: "E")]
        XCTAssertEqual(result.title, "Import Partly Complete")
        XCTAssertTrue(result.message.hasSuffix("2 items couldn’t be imported."))
        XCTAssertEqual(result.imported.map(\.title), ["A", "B", "Settings"])
    }

    func testNothingToImportStillRecordsTheRun() throws {
        let (store, _, cairn) = makeCairnStore()

        let result = try runner(.fixture(home: try makeFixtureHome()), cairnDefaults: cairn).run(store: store)

        XCTAssertFalse(result.importedAnything)
        XCTAssertTrue(cairn.bool(forKey: OpenUsageImport.completedKey))
    }

    func testRotatingRefreshTokenProvidersImportWithoutTokensAndAskToSignInAgain() async throws {
        let claude = Account(kind: .claude, label: "Claude Work")
        let codex = Account(kind: .codex, label: "ChatGPT Personal")
        let grok = Account(kind: .grok, label: "Grok Account")
        let kiroSocial = Account(kind: .kiro, label: "Kiro Social")
        let kiroBuilder = Account(kind: .kiro, label: "Kiro Builder")
        let cursor = Account(kind: .cursor, label: "Cursor Pro")
        let antigravity = Account(kind: .antigravity, label: "Antigravity Work")

        let keychain = FixtureKeychain(accounts: [
            claude.id: Self.fakeOAuth(identity: "claude-id", refreshToken: "claude-refresh"),
            codex.id: Self.fakeOAuth(identity: "codex-id", refreshToken: "codex-refresh"),
            grok.id: Self.fakeOAuth(identity: "grok-id", refreshToken: "grok-refresh"),
            kiroSocial.id: Self.fakeOAuth(identity: "kiro-s-id", refreshToken: "kiro-s-refresh", extras: [KiroLogin.identityProviderKey: "Google"]),
            kiroBuilder.id: Self.fakeOAuth(identity: "kiro-b-id", refreshToken: "kiro-b-refresh", extras: [KiroLogin.identityProviderKey: KiroSignIn.builderID.rawValue]),
            cursor.id: Self.fakeOAuth(identity: "cursor-id", refreshToken: "cursor-refresh"),
            antigravity.id: Self.fakeOAuth(identity: "anti-id", refreshToken: "anti-refresh"),
        ])
        let source = OpenUsageSource.fixture(
            try openUsageValues(accounts: [claude, codex, grok, kiroSocial, kiroBuilder, cursor, antigravity]),
            home: try makeFixtureHome(),
            keychain: keychain
        )
        let (store, vault, cairn) = makeCairnStore()

        let result = try runner(source, cairnDefaults: cairn).run(store: store)
        XCTAssertEqual(result.importedAccounts.count, 7)
        XCTAssertTrue(result.message.contains("4 accounts need Sign In Again."), result.message)

        for (kind, label, identity) in [
            (ProviderKind.claude, "Claude Work", "claude-id"), (.codex, "ChatGPT Personal", "codex-id"),
            (.grok, "Grok Account", "grok-id"), (.kiro, "Kiro Social", "kiro-s-id")
        ] {
            let item = try XCTUnwrap(result.importedAccounts.first { $0.icon == kind.rawValue && $0.title.hasPrefix(label) })
            XCTAssertEqual(item.detail, OpenUsageImportedSignIn.message, label)
            let account = try XCTUnwrap(store.accounts.first { $0.kind == kind && $0.label == label })
            guard case .oauth(let tokens)? = try vault.load(account.id) else {
                XCTFail("\(label): no sign-in saved")
                continue
            }
            XCTAssertNil(tokens.refreshToken, "\(label): the refresh token OpenUsage renews with was copied")
            XCTAssertEqual(tokens.accessToken, "", "\(label): the access token was copied")
            XCTAssertEqual(tokens.extras[OAuthTokens.identityKey], identity, "\(label): the identity Sign In Again checks is kept")

            let http = RoutingHTTPClient { _ in .json("{}") }
            let runtime = AccountProviderRuntime(account: account, vault: vault, http: http)
            let refreshed = await runtime.refresh()
            XCTAssertEqual(refreshed.failure?.message, OpenUsageImportedSignIn.message, label)
            XCTAssertTrue(http.requests.isEmpty, "\(label): a request went out before Sign In Again")
        }

        for (kind, label, refreshToken) in [
            (ProviderKind.kiro, "Kiro Builder", "kiro-b-refresh"),
            (.cursor, "Cursor Pro", "cursor-refresh"),
            (.antigravity, "Antigravity Work", "anti-refresh")
        ] {
            let item = try XCTUnwrap(result.importedAccounts.first { $0.icon == kind.rawValue && $0.title.hasPrefix(label) })
            XCTAssertNil(item.detail, label)
            let account = try XCTUnwrap(store.accounts.first { $0.kind == kind && $0.label == label })
            guard case .oauth(let tokens)? = try vault.load(account.id) else {
                XCTFail("\(label): no sign-in saved")
                continue
            }
            XCTAssertEqual(tokens.refreshToken, refreshToken, label)
            XCTAssertNil(tokens.extras[OpenUsageImportedSignIn.markerKey], label)
        }
    }

    func testASignInWithoutARefreshTokenIsNotTakenForAnImport() async throws {
        let account = Account(kind: .claude, label: "Hub-like")
        let vault = InMemoryCredentialVault()
        try vault.save(.oauth(OAuthTokens(accessToken: "token")), for: account.id)
        let runtime = AccountProviderRuntime(account: account, vault: vault, http: RoutingHTTPClient { _ in .json("{}") })

        let refreshed = await runtime.refresh()
        XCTAssertNotEqual(refreshed.failure?.message, OpenUsageImportedSignIn.message)
    }

    private func assertNoSecrets(in result: OpenUsageImportResult, _ secrets: [String], file: StaticString = #filePath, line: UInt = #line) {
        let groups = [result.imported, result.alreadyInCairn, result.failed, result.notImported]
        let text = groups.joined().flatMap { [$0.title, $0.detail ?? ""] } + [result.title, result.message]
        for secret in secrets {
            XCTAssertFalse(text.contains { $0.contains(secret) }, "the result shows \(secret)", file: file, line: line)
        }
    }
}
