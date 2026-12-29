#if DEBUG || CAIRN_DEVELOPMENT
import Foundation

/// Development builds only: points Import from OpenUsage at a fixture folder instead of OpenUsage's
/// real defaults, config files, and Keychain, so the prompt, the sheet, and the import can be tried
/// without OpenUsage installed and without reading anyone's data. Production release builds compile
/// none of this, and even a development build honors it only under the development bundle id.
///
/// Turn it on with either of:
/// - `CAIRN_OPENUSAGE_FIXTURE=/path/to/folder`
/// - the launch argument `--openusage-fixture /path/to/folder`
///   (`open -n dist/Cairn.app --args --openusage-fixture "$PWD/script/fixtures/openusage-import"`)
///
/// The folder holds, all optional:
/// - `defaults.plist`: OpenUsage's defaults domain, as `defaults export` writes it.
/// - `accounts.json`, `hubs.json`, `layout.json`: the account list, hub list, and 0.8 layout, as
///   OpenUsage saves them, stored under their defaults keys so they can be written by hand.
/// - `keychain.json`: `{"accounts": {"<uuid>": <credential>}, "hubs": {"<uuid>": <hub key>}}`, standing
///   in for OpenUsage's two Keychain services.
/// - `home/`: OpenUsage's home folder, for `.openusage/config.json` and `.config/openusage/`.
///
/// A copied proxy config lands in the folder's `cairn-home/`, never in the real home folder.
struct OpenUsageImportFixture {
    static let environmentKey = "CAIRN_OPENUSAGE_FIXTURE"
    static let argument = "--openusage-fixture"

    let folder: URL

    var home: URL { folder.appending(path: "home", directoryHint: .isDirectory) }
    var cairnHome: URL { folder.appending(path: "cairn-home", directoryHint: .isDirectory) }

    /// The fixture this launch asked for, in the development build only.
    static func current(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> OpenUsageImportFixture? {
        guard bundleIdentifier == APIKeyV1Files.developmentBundleIdentifier else { return nil }
        let path = arguments.firstIndex(of: argument).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            ?? environment[environmentKey]
        guard let path, !path.isEmpty else { return nil }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path(), isDirectory: &isDirectory), isDirectory.boolValue else {
            AppLog.error(.config, "OpenUsage import fixture: \(folder.lastPathComponent) is not a folder, so the import stays off")
            return nil
        }
        return OpenUsageImportFixture(folder: folder)
    }

    /// The fixture as the import's source. A file that doesn't parse is logged and left out, so the
    /// sheet shows what the rest of the fixture holds.
    func source() -> OpenUsageSource {
        var values: [String: Any] = [:]
        if let data = read("defaults.plist") {
            if let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                values = plist
            } else {
                AppLog.error(.config, "OpenUsage import fixture: defaults.plist is not a dictionary")
            }
        }
        for (file, key) in [("accounts.json", OpenUsageImport.accountsKey), ("hubs.json", OpenUsageImport.hubsKey), ("layout.json", OpenUsageImport.layoutKey)] {
            if let data = read(file) { values[key] = data }
        }
        return OpenUsageSource(defaults: OpenUsageDefaults(values), home: home, keychain: keychain())
    }

    private func keychain() -> FixtureFolderKeychain {
        guard let data = read("keychain.json") else { return FixtureFolderKeychain() }
        guard let items = try? JSONDecoder().decode(FixtureKeychainFile.self, from: data) else {
            AppLog.error(.config, "OpenUsage import fixture: keychain.json is not in the expected shape")
            return FixtureFolderKeychain()
        }
        do {
            return FixtureFolderKeychain(
                accounts: try items.accounts.encodedByID(),
                hubs: try items.hubs.encodedByID()
            )
        } catch {
            AppLog.error(.config, "OpenUsage import fixture: keychain.json has an id that is not a UUID")
            return FixtureFolderKeychain()
        }
    }

    private func read(_ file: String) -> Data? {
        let url = folder.appending(path: file)
        guard FileManager.default.fileExists(atPath: url.path()) else { return nil }
        do {
            return try Data(contentsOf: url)
        } catch {
            AppLog.error(.config, "OpenUsage import fixture: cannot read \(file): \(error.localizedDescription)")
            return nil
        }
    }
}

/// `keychain.json`, decoded as Cairn's own credential and hub key types so a malformed fixture shows
/// up here rather than as an unreadable item mid-import.
private struct FixtureKeychainFile: Decodable {
    var accounts: [String: AccountCredential] = [:]
    var hubs: [String: HubKey] = [:]

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accounts = try container.decodeIfPresent([String: AccountCredential].self, forKey: .accounts) ?? [:]
        hubs = try container.decodeIfPresent([String: HubKey].self, forKey: .hubs) ?? [:]
    }

    private enum CodingKeys: String, CodingKey {
        case accounts, hubs
    }
}

private struct FixtureIDError: Error {}

private extension Dictionary where Key == String, Value: Encodable {
    func encodedByID() throws -> [UUID: Data] {
        try reduce(into: [:]) { items, entry in
            guard let id = UUID(uuidString: entry.key) else { throw FixtureIDError() }
            items[id] = try JSONEncoder().encode(entry.value)
        }
    }
}

/// The fixture's stand-in for OpenUsage's Keychain services: read-only, in memory.
struct FixtureFolderKeychain: OpenUsageKeychain {
    var accounts: [UUID: Data] = [:]
    var hubs: [UUID: Data] = [:]

    func accountItem(_ id: UUID) throws -> Data? { accounts[id] }
    func hubItem(_ id: UUID) throws -> Data? { hubs[id] }
}
#endif
