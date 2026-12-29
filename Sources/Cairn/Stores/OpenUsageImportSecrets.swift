import Foundation
import Security

/// Why the import couldn't read one of OpenUsage's Keychain items. The reasons never quote what the
/// item held, nor the raw error, which can.
enum OpenUsageReadFailure: Error, Equatable, Sendable {
    /// The user chose Deny when macOS asked.
    case denied
    /// Not asked for, because the user denied an earlier item in the same import.
    case notAskedAfterDenial
    /// The item is there but isn't in the shape Cairn saves.
    case unreadable
    /// Any other Keychain error, with the system's own message for it.
    case keychain(String?)

    /// `item` names what was being read, such as "sign-in" or "management key".
    func reason(for item: String) -> String {
        switch self {
        case .denied:
            "Access to this \(item) in OpenUsage’s Keychain wasn’t allowed. Import again and choose Allow to bring it over."
        case .notAskedAfterDenial:
            "Cairn stopped asking for OpenUsage’s Keychain items after one wasn’t allowed. Import again to bring it over."
        case .unreadable:
            "Cairn can’t read the \(item) OpenUsage saved."
        case .keychain(let message?):
            "The Keychain couldn’t read this \(item) (\(message))."
        case .keychain(nil):
            "The Keychain couldn’t read this \(item)."
        }
    }
}

/// One Keychain read's outcome.
enum OpenUsageSecret<Value: Sendable & Equatable>: Sendable, Equatable {
    case found(Value)
    /// OpenUsage has no item for this id.
    case missing
    case failed(OpenUsageReadFailure)
}

/// The ids the import needs Keychain items for, in the order it asks for them.
struct OpenUsageSecretRequest: Sendable, Equatable {
    var accountIDs: [UUID] = []
    var hubIDs: [UUID] = []

    var isEmpty: Bool { accountIDs.isEmpty && hubIDs.isEmpty }
}

/// Everything the import read from OpenUsage's Keychain. Held in memory for the import only, never
/// logged, and never written anywhere but Cairn's own Keychain services.
struct OpenUsageSecrets: Sendable {
    var accounts: [UUID: OpenUsageSecret<AccountCredential>] = [:]
    var hubs: [UUID: OpenUsageSecret<HubKey>] = [:]
}

/// Reads the requested items one at a time. Each read can show a macOS prompt and wait on the user,
/// so the flow runs this off the main actor. Once the user denies one item, the rest aren't asked
/// for: macOS would otherwise ask again for every item left.
struct OpenUsageSecretReader: Sendable {
    let keychain: any OpenUsageKeychain

    func read(_ request: OpenUsageSecretRequest) -> OpenUsageSecrets {
        var secrets = OpenUsageSecrets()
        var denied = false
        for id in request.accountIDs {
            secrets.accounts[id] = denied ? .failed(.notAskedAfterDenial) : Self.decode(AccountCredential.self) { try keychain.accountItem(id) }
            if secrets.accounts[id] == .failed(.denied) { denied = true }
        }
        for id in request.hubIDs {
            secrets.hubs[id] = denied ? .failed(.notAskedAfterDenial) : Self.decode(HubKey.self) { try keychain.hubItem(id) }
            if secrets.hubs[id] == .failed(.denied) { denied = true }
        }
        return secrets
    }

    private static func decode<Value: Decodable & Sendable & Equatable>(
        _ type: Value.Type, _ load: () throws -> Data?
    ) -> OpenUsageSecret<Value> {
        let data: Data
        do {
            guard let found = try load() else { return .missing }
            data = found
        } catch {
            return .failed(failure(for: error))
        }
        guard let value = try? JSONDecoder().decode(type, from: data) else { return .failed(.unreadable) }
        return .found(value)
    }

    /// The user canceling the prompt, or failing its password, is a denial; anything else is a
    /// Keychain error told in the system's words.
    static func failure(for error: any Error) -> OpenUsageReadFailure {
        guard case KeychainVaultError.status(let status) = error else { return .keychain(nil) }
        if status == errSecUserCanceled || status == errSecAuthFailed { return .denied }
        return .keychain(SecCopyErrorMessageString(status, nil) as String?)
    }
}
