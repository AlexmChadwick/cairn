import XCTest
@testable import Cairn

final class OpenUsageImportDetectionTests: XCTestCase {
    func testOnlyTheReleaseBundleOffersTheImport() {
        XCTAssertTrue(OpenUsageImport.isAvailable(bundleIdentifier: "com.alexmchadwick.cairn"))
        XCTAssertFalse(OpenUsageImport.isAvailable(bundleIdentifier: "com.alexmchadwick.cairn.dev"))
        XCTAssertFalse(OpenUsageImport.isAvailable(bundleIdentifier: "com.alexmchadwick.cairn.dev.demo"))
        XCTAssertFalse(OpenUsageImport.isAvailable(bundleIdentifier: nil))
    }

    func testEachSavedSignalCountsAsOpenUsageBeingHere() throws {
        let home = try makeFixtureHome()
        XCTAssertFalse(OpenUsageImport.isPresent(in: .fixture(home: home)), "an empty domain and home is no OpenUsage")
        for key in [OpenUsageImport.accountsKey, OpenUsageImport.layoutKey, OpenUsageImport.schemaStampKey] {
            XCTAssertTrue(OpenUsageImport.isPresent(in: .fixture([key: Data("[]".utf8)], home: home)), key)
        }
        XCTAssertTrue(OpenUsageImport.isPresent(in: .fixture(home: try makeFixtureHome([".openusage/config.json": "{}"]))))
        XCTAssertTrue(OpenUsageImport.isPresent(in: .fixture(home: try makeFixtureHome([".config/openusage/zai.json": "{}"]))))
        XCTAssertFalse(OpenUsageImport.isPresent(in: .fixture(["appearance": "dark"], home: home)), "a lone setting isn't enough")
    }

    func testThePromptShowsUntilItIsAnsweredOrAnImportRuns() throws {
        let source = OpenUsageSource.fixture([OpenUsageImport.schemaStampKey: 2], home: try makeFixtureHome())
        let cairn = isolatedDefaults()
        XCTAssertTrue(OpenUsageImport.shouldPrompt(cairnDefaults: cairn, source: source))

        cairn.set(true, forKey: OpenUsageImport.dismissedKey)
        XCTAssertFalse(OpenUsageImport.shouldPrompt(cairnDefaults: cairn, source: source), "Not Now is final")

        let imported = isolatedDefaults()
        imported.set(true, forKey: OpenUsageImport.completedKey)
        XCTAssertFalse(OpenUsageImport.shouldPrompt(cairnDefaults: imported, source: source), "an import from Settings answers it too")

        XCTAssertFalse(OpenUsageImport.shouldPrompt(cairnDefaults: isolatedDefaults(), source: .fixture(home: try makeFixtureHome())))
    }

    func testTheFlagsLiveInCairnsOwnDomain() {
        XCTAssertTrue(OpenUsageImport.dismissedKey.hasPrefix("cairn."))
        XCTAssertTrue(OpenUsageImport.completedKey.hasPrefix("cairn."))
    }
}

@MainActor
final class OpenUsageImportPreviewTests: XCTestCase {
    private func preview(
        _ values: [String: Any] = [:],
        home: URL? = nil,
        cairnHome: URL? = nil,
        cairnAccounts: [Account] = [],
        cairnHubs: [CLIProxyHub] = [],
        cairnHasLayout: Bool = false,
        keychain: FixtureKeychain = FixtureKeychain()
    ) throws -> OpenUsageImportPreview {
        OpenUsageImportPreviewer(
            source: .fixture(values, home: try home ?? makeFixtureHome(), keychain: keychain),
            cairnHome: try cairnHome ?? makeFixtureHome(),
            cairnAccounts: cairnAccounts,
            cairnHubs: cairnHubs,
            cairnHasLayout: cairnHasLayout
        ).make()
    }

    func testListsAccountsInTheOrderOpenUsageAddedThemWithoutTheKeychain() throws {
        let claude = Account(kind: .claude, label: "Work", addedAt: Date(timeIntervalSinceReferenceDate: 1))
        let cursor = Account(kind: .cursor, label: "Team", addedAt: Date(timeIntervalSinceReferenceDate: 2))
        let second = Account(kind: .claude, label: "Personal", addedAt: Date(timeIntervalSinceReferenceDate: 3))
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-key")])

        let result = try preview(openUsageValues(accounts: [second, cursor, claude]), keychain: keychain)

        XCTAssertEqual(result.accounts.map(\.label), ["Work", "Team", "Personal"])
        XCTAssertEqual(result.providerNames, ["Claude", "Cursor"])
        XCTAssertTrue(keychain.accountReads.isEmpty && keychain.hubReads.isEmpty, "the preview never opens the Keychain")
    }

    func testMarksAnOrganizationCairnAlreadyHas() throws {
        let org = Account(kind: .copilot, label: "Acme Billing", organization: "acme")
        let cairnOrg = Account(kind: .copilot, label: "Acme", organization: "ACME")

        let result = try preview(openUsageValues(accounts: [org]), cairnAccounts: [cairnOrg])

        XCTAssertEqual(result.accounts.first?.note, OpenUsageImportPreview.alreadyInCairn)
    }

    func testHubsCountTheirAccountsAndListApartFromThem() throws {
        let hub = CLIProxyHub(url: URL(string: "http://mini.local:8317")!)
        let login = HubLogin(id: "a", authIndex: "index-a", provider: "claude", label: "Hub", isOAuth: true, isDisabled: false, chatGPTAccountID: nil)
        let onHub = Account(kind: .claude, label: "Hub Login", hub: try XCTUnwrap(HubLink(hub: hub, login: login)))

        let fresh = try preview(openUsageValues(accounts: [onHub], hubs: [hub]))
        let known = try preview(openUsageValues(accounts: [onHub], hubs: [hub]), cairnHubs: [CLIProxyHub(url: hub.url)])

        XCTAssertTrue(fresh.accounts.isEmpty, "a hub's accounts come with the hub")
        XCTAssertEqual(fresh.hubs.map(\.host), ["mini.local:8317"])
        XCTAssertEqual(fresh.hubs.first?.accountCount, 1)
        XCTAssertEqual(fresh.hubs.first?.isDuplicate, false)
        XCTAssertEqual(known.hubs.first?.isDuplicate, true)
    }

    func testPriorityOrderFollowsTheSavedLayout() throws {
        let claude = Account(kind: .claude, label: "Work")
        let cursor = Account(kind: .cursor, label: "Team")
        let layout = try JSONEncoder().encode(LayoutState(providerOrder: [cursor.cardID, "gone@00000000", claude.cardID]))
        let values = try openUsageValues(accounts: [claude, cursor], extra: [OpenUsageImport.layoutKey: layout])

        let carried = try preview(values)
        let kept = try preview(values, cairnHasLayout: true)

        XCTAssertEqual(carried.priorityOrder?.map(\.label), ["Team", "Work"], "ids of accounts that won't import are left out")
        XCTAssertNil(kept.priorityOrder, "a layout Cairn already saved is never replaced")
        XCTAssertTrue(kept.notImported.contains(OpenUsageImportPreview.keepsCairnLayout))
    }

    func testPriorityOrderFallsBackToThe07ProviderOrder() throws {
        let claude = Account(kind: .claude, label: "Work")
        let zai = Account(kind: .zai, label: "Z")
        let values = try openUsageValues(accounts: [claude, zai], extra: [
            "openusage.layout.v1.providerOrder": ["zai", "cursor", "claude"],
            OpenUsageLayoutKeys.enabledProviders: ["zai", "claude"],
        ])

        XCTAssertEqual(try preview(values).priorityOrder?.map(\.kind), [.zai, .claude])
    }

    func testSettingsListOnlyValuesCairnKnowsWithTheirLabels() throws {
        let result = try preview([
            "appearance": "dark",
            "timeFormat": "13h",
            "menuBarLimit": "upToTwo",
            "priorityWarning": 40,
            "paceMarks": true,
            "menuBarStyle": "bars",
            "betaUpdatesEnabled": true,
            "openusage.notifications.underTenPercent": true,
            "openusage.notifications.useItOrLoseIt": false,
        ])

        XCTAssertEqual(result.settings, [
            .init(label: "Theme", value: "Dark"),
            .init(label: "Max Items in Menu Bar", value: "Up to 2"),
            .init(label: "Warning", value: "40% left"),
            .init(label: "Pace Marks", value: "On"),
            .init(label: "Notifications", value: "1 On"),
        ])
    }

    func testTheFixedNotImportedRowsAlwaysShowWithHonestReasons() throws {
        let rows = try preview().notImported

        XCTAssertEqual(rows.map(\.title), ["Menu Bar Icon Style", "Refresh Interval", "Launch at Login"])
        XCTAssertTrue(rows[0].reason.contains("OpenUsage has no Icon Style setting"))
        XCTAssertTrue(rows[1].reason.contains("5 minutes") && rows[1].reason.contains("isn’t a saved setting"))
        XCTAssertTrue(rows[2].reason.contains("Turn it on"))
    }

    func testAnEntryThisBuildCantReadIsListedWithWhy() throws {
        let later = #"{"id":"F00DF00D-0000-4000-8000-000000000000","kind":"future-provider","label":"Later","addedAt":0}"#
        let broken = #"{"kind":"claude","label":"Broken"}"#

        let result = try preview([OpenUsageImport.accountsKey: Data("[\(later),\(broken)]".utf8)])

        XCTAssertEqual(result.notImported.prefix(2).map(\.title), ["Later", "Broken"])
        XCTAssertTrue(result.notImported[0].reason.contains("doesn’t support its provider"))
        XCTAssertTrue(result.accounts.isEmpty)
    }

    func testOffersTheProxyOnlyWhenCairnHasNoneOfItsOwn() throws {
        let home = try makeFixtureHome([".openusage/config.json": "{}"])

        XCTAssertTrue(try preview(home: home).offersProxyCopy)
        XCTAssertFalse(try preview(home: home, cairnHome: makeFixtureHome([".cairn/config.json": "{}"])).offersProxyCopy)
        XCTAssertFalse(try preview().offersProxyCopy)
    }

    func testListsThe07KeysOpenUsageNeverTook() throws {
        let files = [".config/openusage/openrouter.json": #"{"apiKey":"fake-or-key"}"#, ".config/openusage/zai.json": #"{"apiKey":"  "}"#]

        let fresh = try preview(home: makeFixtureHome(files))
        let openRouterOnly = [".config/openusage/openrouter.json": #"{"apiKey":"fake-or-key"}"#]
        let taken = try preview(openUsageValues(accounts: [Account(kind: .openrouter, label: "OR")]), home: makeFixtureHome(openRouterOnly))
        let stamped = try preview(["openusage.apiKeyFiles.v1.imported.openrouter": true], home: makeFixtureHome(openRouterOnly))
        let turnedOff = try preview([OpenUsageLayoutKeys.enabledProviders: ["claude"]], home: makeFixtureHome(files))

        XCTAssertEqual(fresh.accounts.map(\.kind), [.openrouter, .zai], "the preview goes by the file existing, not by its key")
        XCTAssertEqual(fresh.accounts.first?.note, "From OpenUsage 0.7")
        XCTAssertEqual(taken.accounts.map(\.label), ["OR"], "0.8 already has the provider, so the file stays out")
        XCTAssertTrue(stamped.accounts.isEmpty, "0.8 handled the file, and the user removed what it added")
        XCTAssertTrue(turnedOff.accounts.isEmpty, "0.7.x had the provider off")
    }

    func testAny07KeyFileThatExistsIsListedWithoutBeingOpened() throws {
        for contents in [#"{"apiKey":7}"#, #"{"token":"fake-or-key"}"#, "not json", #"["fake-or-key"]"#] {
            let home = try makeFixtureHome([".config/openusage/openrouter.json": contents])
            XCTAssertEqual(try preview(home: home).accounts.map(\.kind), [.openrouter], contents)
        }
        XCTAssertTrue(try preview().accounts.isEmpty, "no file, no row")
    }

    func testThePreviewChecksThe07KeyFilesExistWithoutOpeningThem() throws {
        let home = try makeFixtureHome([
            ".config/openusage/openrouter.json": #"{"apiKey":"fake-or-key"}"#,
            ".config/openusage/zai.json": #"{"apiKey":"fake-zai-key"}"#,
        ])
        let keyChecks = RecordingKeyFileChecks()
        let source = OpenUsageSource.fixture(home: home, keyFileChecks: keyChecks)

        let result = OpenUsageImportPreviewer(source: source, cairnHome: try makeFixtureHome(), cairnAccounts: [], cairnHubs: [], cairnHasLayout: false).make()

        XCTAssertEqual(result.accounts.map(\.kind), [.openrouter, .zai])
        XCTAssertEqual(keyChecks.checks, ["openrouter.json", "zai.json"], "the preview only asks whether each file exists; it holds no reader")
        XCTAssertFalse(String(describing: result).contains("fake-or-key"), "the preview holds no key")
        XCTAssertFalse(String(describing: result).contains("fake-zai-key"), "the preview holds no key")
    }

    func testIsEmptyWhenThereIsNothingToCopy() throws {
        XCTAssertTrue(try preview().isEmpty)
        XCTAssertTrue(try preview(["menuBarStyle": "bars", "appearance": "neon"]).isEmpty, "only values Cairn can't use")
        XCTAssertFalse(try preview(["appearance": "light"]).isEmpty)
    }
}
