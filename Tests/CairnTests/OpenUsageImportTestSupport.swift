import Foundation
import XCTest
@testable import Cairn

/// A stand-in for OpenUsage's two Keychain services. Tests never call the Security framework, and
/// never read or write the real `com.robinebers.openusage` domain or Keychain items. Every value in
/// here is an obvious fake.
final class FixtureKeychain: OpenUsageKeychain, @unchecked Sendable {
    private let lock = NSLock()
    private var accountData: [UUID: Data]
    private var hubData: [UUID: Data]
    private var accountErrors: [UUID: any Error] = [:]
    private var _accountReads: [UUID] = []
    private var _hubReads: [UUID] = []
    private var _readsOnMainThread = 0

    init(accounts: [UUID: AccountCredential] = [:], hubs: [UUID: HubKey] = [:]) {
        accountData = accounts.mapValues { try! JSONEncoder().encode($0) }
        hubData = hubs.mapValues { try! JSONEncoder().encode($0) }
    }

    var accountReads: [UUID] { lock.withLock { _accountReads } }
    var hubReads: [UUID] { lock.withLock { _hubReads } }
    /// How many reads ran on the main thread, where a waiting macOS prompt would freeze the sheet.
    var readsOnMainThread: Int { lock.withLock { _readsOnMainThread } }

    func setRawAccountItem(_ data: Data, for id: UUID) {
        lock.withLock { accountData[id] = data }
    }

    func failAccountRead(_ id: UUID, with error: any Error) {
        lock.withLock { accountErrors[id] = error }
    }

    func accountItem(_ id: UUID) throws -> Data? {
        let onMain = Thread.isMainThread
        return try lock.withLock {
            _accountReads.append(id)
            if onMain { _readsOnMainThread += 1 }
            if let error = accountErrors[id] { throw error }
            return accountData[id]
        }
    }

    func hubItem(_ id: UUID) throws -> Data? {
        let onMain = Thread.isMainThread
        return lock.withLock {
            _hubReads.append(id)
            if onMain { _readsOnMainThread += 1 }
            return hubData[id]
        }
    }
}

/// Existence checks over a test's temporary home, recording which file each one asked about.
final class RecordingKeyFileChecks: OpenUsageKeyFileChecks, @unchecked Sendable {
    private let lock = NSLock()
    private let files = LiveOpenUsageKeyFileChecks()
    private var _checks: [String] = []

    /// File names whose existence was checked.
    var checks: [String] { lock.withLock { _checks } }

    func exists(at url: URL) -> Bool {
        lock.withLock { _checks.append(url.lastPathComponent) }
        return files.exists(at: url)
    }
}

/// The real 0.7.x key reads over a test's temporary home, recording which file each one opened. Only
/// the runner and the flow take one, so a test that hands it to the source cannot even compile.
final class RecordingKeyReader: OpenUsageKeyReading, @unchecked Sendable {
    private let lock = NSLock()
    private let reader = LiveOpenUsageKeyReader()
    private var _keyReads: [String] = []

    /// File names whose key was read.
    var keyReads: [String] { lock.withLock { _keyReads } }

    func key(at url: URL) -> String? {
        lock.withLock { _keyReads.append(url.lastPathComponent) }
        return reader.key(at: url)
    }
}

struct OpenUsageFixtureError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension OpenUsageSource {
    /// A test source: a plain dictionary for OpenUsage's defaults, a temporary home folder, a fixture
    /// Keychain, and existence checks for the 0.7.x key files under that home.
    static func fixture(
        _ values: [String: Any] = [:],
        home: URL,
        keychain: FixtureKeychain = FixtureKeychain(),
        keyFileChecks: any OpenUsageKeyFileChecks = LiveOpenUsageKeyFileChecks()
    ) -> OpenUsageSource {
        OpenUsageSource(defaults: OpenUsageDefaults(values), home: home, keychain: keychain, keyFileChecks: keyFileChecks)
    }
}

extension XCTestCase {
    /// A temporary home folder holding `files`, removed when the test ends.
    func makeFixtureHome(_ files: [String: String] = [:]) throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "OpenUsageImport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        for (path, contents) in files {
            let url = home.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: home) }
        return home
    }

    /// OpenUsage's defaults as 0.8 saves them: its account list and hub list as JSON data, plus `extra`.
    func openUsageValues(accounts: [Account] = [], hubs: [CLIProxyHub] = [], extra: [String: Any] = [:]) throws -> [String: Any] {
        var values = extra
        if !accounts.isEmpty { values[OpenUsageImport.accountsKey] = try JSONEncoder().encode(accounts) }
        if !hubs.isEmpty { values[OpenUsageImport.hubsKey] = try JSONEncoder().encode(hubs) }
        return values
    }

    /// An OAuth sign-in with a fake token, told apart from others only by `identity`.
    static func fakeOAuth(identity: String?, refreshToken: String? = nil, extras: [String: String] = [:]) -> AccountCredential {
        var allExtras = extras
        if let identity { allExtras[OAuthTokens.identityKey] = identity }
        return .oauth(OAuthTokens(accessToken: "fake-access-\(UUID().uuidString)", refreshToken: refreshToken, extras: allExtras))
    }

    /// A Cairn account store over a throwaway suite and in-memory vaults.
    @MainActor
    func makeCairnStore(defaults: UserDefaults? = nil) -> (store: AccountStore, vault: InMemoryCredentialVault, defaults: UserDefaults) {
        let defaults = defaults ?? isolatedDefaults()
        let vault = InMemoryCredentialVault()
        return (AccountStore(defaults: defaults, vault: vault, hubKeys: InMemoryHubKeyVault()), vault, defaults)
    }
}
