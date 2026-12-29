import Foundation

/// The OpenUsage 0.8.0-beta.6 locations Cairn's import reads, and the Cairn defaults keys that
/// remember the one-time prompt. Cairn never writes any of the OpenUsage locations.
enum OpenUsageImport {
    static let suiteName = "com.robinebers.openusage"
    static let accountKeychainService = "com.robinebers.openusage.accounts"
    static let hubKeychainService = "com.robinebers.openusage.cliproxy-hubs"

    /// Whether the one-time prompt was answered, and whether an import ran. Both live in Cairn's own
    /// defaults; nothing is ever stamped in OpenUsage's.
    static let dismissedKey = "cairn.openUsageImport.dismissed"
    static let completedKey = "cairn.openUsageImport.completed"

    static let accountsKey = "accounts.v1"
    static let hubsKey = "cliproxyHubs.v1"
    static let layoutKey = "openusage.layout.v2"
    static let schemaStampKey = "openusage.settings.schemaVersion"

    static let configFile = ".openusage/config.json"
    static let configDirectory = ".config/openusage"
    /// Where Cairn reads its own proxy config, relative to its home folder.
    static let cairnConfigFile = ".cairn/config.json"

    /// The release build is the only one that offers the import. The development builds leave other
    /// apps' data alone, as `APIKeyV1Files` does, so a dev run never reads OpenUsage's Keychain; they
    /// offer it only over a fixture folder (`OpenUsageImportFixture`).
    static func isAvailable(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> Bool {
        #if DEBUG || CAIRN_DEVELOPMENT
        if OpenUsageImportFixture.current(bundleIdentifier: bundleIdentifier) != nil { return true }
        #endif
        return bundleIdentifier == "com.alexmchadwick.cairn"
    }

    /// Where a copied proxy config lands: the home folder, or a development fixture's own folder.
    static var cairnHome: URL {
        #if DEBUG || CAIRN_DEVELOPMENT
        if let fixture = OpenUsageImportFixture.current() { return fixture.cairnHome }
        #endif
        return .homeDirectory
    }

    /// Whether OpenUsage is on this Mac: its saved accounts, layout, or settings stamp in its defaults
    /// domain, or one of its config paths existing. Opens no file and reads no Keychain item.
    static func isPresent(in source: OpenUsageSource) -> Bool {
        let defaults = source.defaults
        if [accountsKey, layoutKey, schemaStampKey].contains(where: { defaults.object(forKey: $0) != nil }) { return true }
        let files = FileManager.default
        return files.fileExists(atPath: source.home.appending(path: configDirectory).path())
            || files.fileExists(atPath: source.home.appending(path: configFile).path())
    }

    /// Whether the one-time first-launch prompt shows: OpenUsage is on this Mac, the user hasn't
    /// answered the prompt, and no import has run yet.
    static func shouldPrompt(cairnDefaults: UserDefaults, source: OpenUsageSource) -> Bool {
        !cairnDefaults.bool(forKey: dismissedKey)
            && !cairnDefaults.bool(forKey: completedKey)
            && isPresent(in: source)
    }
}

/// A read-only snapshot of OpenUsage's saved defaults. Production fills it from OpenUsage's own
/// persistent domain, so neither Cairn's domain nor the global one can leak into what it reports;
/// tests fill it from a plain dictionary.
struct OpenUsageDefaults {
    private let values: [String: Any]

    init(_ values: [String: Any] = [:]) {
        self.values = values
    }

    var keys: [String] { Array(values.keys) }

    func object(forKey key: String) -> Any? { values[key] }
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func string(forKey key: String) -> String? { values[key] as? String }
    func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}

/// OpenUsage's two Keychain services, read one item at a time. Read-only: the import never adds,
/// updates, or deletes an OpenUsage item.
protocol OpenUsageKeychain: Sendable {
    /// One account's saved sign-in, as the JSON of an `AccountCredential`.
    func accountItem(_ id: UUID) throws -> Data?
    /// One hub's saved management key, as the JSON of a `HubKey`.
    func hubItem(_ id: UUID) throws -> Data?
}

/// The production Keychain: ordinary Security framework reads of OpenUsage's own generic-password
/// items. macOS asks the user before handing another app's item to Cairn; that is expected.
struct LiveOpenUsageKeychain: OpenUsageKeychain {
    private let accounts = KeychainItems(service: OpenUsageImport.accountKeychainService)
    private let hubs = KeychainItems(service: OpenUsageImport.hubKeychainService)

    func accountItem(_ id: UUID) throws -> Data? { try accounts.load(id) }
    func hubItem(_ id: UUID) throws -> Data? { try hubs.load(id) }
}

/// Whether OpenUsage 0.7.x's `{"apiKey": "<key>"}` files exist. This is all the preview and detection can
/// ask: the protocol has no way to open a file, and `OpenUsageSource` holds nothing else.
protocol OpenUsageKeyFileChecks: Sendable {
    /// Whether the file is there. Never opens it.
    func exists(at url: URL) -> Bool
}

/// The files on disk, checked for existence only.
struct LiveOpenUsageKeyFileChecks: OpenUsageKeyFileChecks {
    func exists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path())
    }
}

/// Everywhere the import reads OpenUsage: its defaults, its config folders under `home`, and its
/// Keychain. Only the import itself reaches `keychain`, and the source holds no way to open a 0.7.x
/// key file (the import gets an `OpenUsageKeyReading` of its own), so detection and the preview cannot
/// prompt, open an OpenUsage file, or hold a key. Tests inject a
/// dictionary, a temporary home, and a fixture Keychain, so they never touch the real OpenUsage domain
/// or Keychain items.
struct OpenUsageSource {
    let defaults: OpenUsageDefaults
    let home: URL
    let keychain: any OpenUsageKeychain
    var keyFileChecks: any OpenUsageKeyFileChecks = LiveOpenUsageKeyFileChecks()

    /// OpenUsage's own persistent domain, home folder, and Keychain services; in a development
    /// build launched with a fixture folder, that folder instead.
    static func live(home: URL = .homeDirectory) -> OpenUsageSource {
        #if DEBUG || CAIRN_DEVELOPMENT
        if let fixture = OpenUsageImportFixture.current() { return fixture.source() }
        #endif
        return OpenUsageSource(
            defaults: OpenUsageDefaults(UserDefaults.standard.persistentDomain(forName: OpenUsageImport.suiteName) ?? [:]),
            home: home,
            keychain: LiveOpenUsageKeychain()
        )
    }
}
