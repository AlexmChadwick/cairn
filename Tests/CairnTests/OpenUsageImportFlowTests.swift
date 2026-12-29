import SwiftUI
import XCTest
@testable import Cairn

@MainActor
final class OpenUsageImportFlowTests: XCTestCase {
    func testImportsOnceOffTheMainThreadAndHandsOverTheResult() async throws {
        let claude = Account(kind: .claude, label: "Work")
        let hub = CLIProxyHub(url: URL(string: "https://hub.example.com")!)
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-claude")], hubs: [hub.id: HubKey(key: "fake-mgmt", url: hub.url)])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude], hubs: [hub]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()
        var finished: [OpenUsageImportResult] = []
        let flow = OpenUsageImportFlow(store: store, source: source, cairnDefaults: cairn, cairnHome: try makeFixtureHome()) {
            finished.append($0)
        }
        XCTAssertEqual(flow.phase, .preview)
        XCTAssertEqual(flow.preview.accounts.map(\.label), ["Work"])
        XCTAssertTrue(keychain.accountReads.isEmpty, "opening the sheet reads no Keychain item")

        await flow.importNow()

        guard case .result(let result) = flow.phase else { return XCTFail("the flow ends on its result") }
        XCTAssertEqual(result.importedAccounts.map(\.title), ["Work (Claude)"])
        XCTAssertEqual(result.connectedHubs.count, 1)
        XCTAssertEqual(finished, [result], "whoever opened the sheet hears about it once")
        XCTAssertEqual(keychain.readsOnMainThread, 0, "a waiting Keychain prompt never blocks the main thread")

        await flow.importNow()

        XCTAssertEqual(store.accounts.count, 1, "a second Import does nothing")
        XCTAssertEqual(keychain.accountReads, [claude.id])
        XCTAssertEqual(finished.count, 1)
    }

    func testThe07KeysAreReadOnlyWhenTheImportRuns() async throws {
        let home = try makeFixtureHome([".config/openusage/openrouter.json": #"{"apiKey":"fake-or-legacy"}"#])
        let keyReader = RecordingKeyReader()
        let (store, vault, cairn) = makeCairnStore()
        let flow = OpenUsageImportFlow(store: store, source: .fixture(home: home), cairnDefaults: cairn, cairnHome: try makeFixtureHome(), keyReader: keyReader)
        XCTAssertEqual(flow.preview.accounts.map(\.kind), [.openrouter])
        XCTAssertTrue(keyReader.keyReads.isEmpty, "opening the sheet reads no 0.7.x key")

        await flow.importNow()

        XCTAssertEqual(keyReader.keyReads, ["openrouter.json"])
        XCTAssertEqual(try vault.load(try XCTUnwrap(store.accounts.first).id), .apiKey("fake-or-legacy"))
    }

    func testAnUncheckedProxyOfferLeavesTheConfigAlone() async throws {
        let home = try makeFixtureHome([".openusage/config.json": #"{"proxy":{"enabled":false}}"#])
        let (store, _, cairn) = makeCairnStore()
        let flow = OpenUsageImportFlow(store: store, source: .fixture(home: home), cairnDefaults: cairn, cairnHome: home)
        XCTAssertTrue(flow.preview.offersProxyCopy)

        flow.copiesProxyConfig = false
        await flow.importNow()

        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appending(path: ".cairn/config.json").path()))
    }

    func testAnEmptyPreviewNeverImports() async throws {
        let (store, _, cairn) = makeCairnStore()
        let flow = OpenUsageImportFlow(store: store, source: .fixture(home: try makeFixtureHome()), cairnDefaults: cairn, cairnHome: try makeFixtureHome())

        await flow.importNow()

        XCTAssertEqual(flow.phase, .preview)
        XCTAssertFalse(cairn.bool(forKey: OpenUsageImport.completedKey))
    }

    func testThePreviewKnowsWhenCairnAlreadyHasALayout() throws {
        let claude = Account(kind: .claude, label: "Work")
        let layout = try JSONEncoder().encode(LayoutState(providerOrder: [claude.cardID]))
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude], extra: [OpenUsageImport.layoutKey: layout]), home: try makeFixtureHome())
        let (store, _, cairn) = makeCairnStore()
        cairn.set(try JSONEncoder().encode(LayoutState()), forKey: LayoutPersistence.key)

        let flow = OpenUsageImportFlow(store: store, source: source, cairnDefaults: cairn, cairnHome: try makeFixtureHome())

        XCTAssertNil(flow.preview.priorityOrder)
        XCTAssertTrue(flow.preview.notImported.contains(OpenUsageImportPreview.keepsCairnLayout))
    }
}

/// Looking for OpenUsage, offering the prompt, and building the preview make no OpenUsage Keychain call at all,
/// not even a lookup; the first one is the Import button.
@MainActor
final class OpenUsageKeychainTimingTests: XCTestCase {
    func testNoKeychainCallHappensUntilImportIsChosen() async throws {
        let claude = Account(kind: .claude, label: "Work")
        let hub = CLIProxyHub(url: URL(string: "https://hub.example.com")!)
        let keychain = FixtureKeychain(accounts: [claude.id: .apiKey("fake-claude")], hubs: [hub.id: HubKey(key: "fake-mgmt", url: hub.url)])
        let source = OpenUsageSource.fixture(try openUsageValues(accounts: [claude], hubs: [hub]), home: try makeFixtureHome(), keychain: keychain)
        let (store, _, cairn) = makeCairnStore()

        XCTAssertTrue(OpenUsageImport.isPresent(in: source))
        XCTAssertTrue(OpenUsageImport.shouldPrompt(cairnDefaults: cairn, source: source))
        let flow = OpenUsageImportFlow(store: store, source: source, cairnDefaults: cairn, cairnHome: try makeFixtureHome())
        XCTAssertFalse(flow.preview.isEmpty)
        XCTAssertEqual(keychain.accountReads.count + keychain.hubReads.count, 0, "detection, the prompt check, and the preview never touch OpenUsage’s Keychain")

        await flow.importNow()
        XCTAssertEqual(keychain.accountReads, [claude.id], "the first account read is the import's")
        XCTAssertEqual(keychain.hubReads, [hub.id])
    }
}

/// The first-launch prompt reads nothing for the preview until the user chooses Import….
@MainActor
final class OpenUsageImportPromptTests: QuietWindowTestCase {
    func testShowingThePromptBuildsNoFlow() async throws {
        let built = BuildCount()
        let (store, _, cairn) = makeCairnStore()
        let home = try makeFixtureHome()
        let prompt = OpenUsageImportPromptView(
            makeFlow: {
                built.value += 1
                return OpenUsageImportFlow(store: store, source: .fixture(home: home), cairnDefaults: cairn, cairnHome: home)
            },
            answer: {},
            close: {},
            resize: { _ in }
        )
        let (window, host) = show(prompt, in: .borderless, size: CGSize(width: OpenUsageImportSheet.width, height: 400))
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()

        XCTAssertEqual(built.value, 0, "the preview and its key-file checks wait for Import…")
    }
}

@MainActor
private final class BuildCount {
    var value = 0
}
