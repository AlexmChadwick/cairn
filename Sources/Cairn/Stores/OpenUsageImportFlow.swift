import Foundation
import Observation

/// Drives the import sheet: the preview, the run, and the result. The Keychain reads run off the main
/// actor, since each one can wait on a macOS prompt, so the sheet's progress keeps moving meanwhile.
@MainActor
@Observable
final class OpenUsageImportFlow: Identifiable {
    enum Phase: Equatable {
        case preview
        case importing
        case result(OpenUsageImportResult)
    }

    private(set) var phase: Phase = .preview
    let preview: OpenUsageImportPreview
    /// Whether the proxy offer is checked. The offer only shows when OpenUsage has a proxy config and
    /// Cairn has none of its own.
    var copiesProxyConfig = true

    @ObservationIgnored private let store: AccountStore
    @ObservationIgnored private let source: OpenUsageSource
    @ObservationIgnored private let cairnDefaults: UserDefaults
    @ObservationIgnored private let cairnHome: URL
    @ObservationIgnored private let keyReader: any OpenUsageKeyReading
    @ObservationIgnored private let onFinished: (OpenUsageImportResult) -> Void

    init(
        store: AccountStore,
        source: OpenUsageSource,
        cairnDefaults: UserDefaults,
        cairnHome: URL = .homeDirectory,
        keyReader: any OpenUsageKeyReading = LiveOpenUsageKeyReader(),
        onFinished: @escaping (OpenUsageImportResult) -> Void = { _ in }
    ) {
        self.store = store
        self.source = source
        self.cairnDefaults = cairnDefaults
        self.cairnHome = cairnHome
        self.keyReader = keyReader
        self.onFinished = onFinished
        preview = OpenUsageImportPreviewer(
            source: source,
            cairnHome: cairnHome,
            cairnAccounts: store.accounts,
            cairnHubs: store.hubs,
            cairnHasLayout: cairnDefaults.data(forKey: LayoutPersistence.key) != nil
        ).make()
    }

    /// The live import into the running app, reading OpenUsage's real domain and Keychain, or a
    /// development fixture. Only the release build offers the real one; see `OpenUsageImport.isAvailable`.
    static func live(container: AppContainer, source: OpenUsageSource) -> OpenUsageImportFlow {
        OpenUsageImportFlow(store: container.accounts, source: source, cairnDefaults: .standard, cairnHome: OpenUsageImport.cairnHome) { _ in
            container.adoptOpenUsageImport()
        }
    }

    var isImporting: Bool { phase == .importing }

    func importNow() async {
        guard phase == .preview, !preview.isEmpty else { return }
        phase = .importing
        let runner = OpenUsageImportRunner(
            source: source,
            cairnDefaults: cairnDefaults,
            cairnHome: cairnHome,
            copyProxyConfig: preview.offersProxyCopy && copiesProxyConfig,
            keyReader: keyReader
        )
        let request = runner.secretRequest(store: store)
        let reader = OpenUsageSecretReader(keychain: source.keychain)
        var secrets = OpenUsageSecrets()
        if !request.isEmpty {
            secrets = await Task.detached(priority: .userInitiated) { reader.read(request) }.value
        }
        let result = runner.apply(secrets, store: store)
        phase = .result(result)
        onFinished(result)
    }
}
