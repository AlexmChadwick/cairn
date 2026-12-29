import Foundation

/// Reads OpenUsage 0.7.x's `{"apiKey": "<key>"}` files. Only the import runner and the flow that starts it
/// take one, after the user chooses Import; `OpenUsageSource` and the preview types never hold one.
protocol OpenUsageKeyReading: Sendable {
    /// The file's key, trimmed, or nil when it holds none.
    func key(at url: URL) -> String?
}

/// The files on disk. One that can't be read or isn't the expected shape is logged by name only.
struct LiveOpenUsageKeyReader: OpenUsageKeyReading {
    func key(at url: URL) -> String? {
        guard let data = Self.read(url) else { return nil }
        do {
            let key = try JSONDecoder().decode(SavedKey.self, from: data).apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty ? nil : key
        } catch {
            AppLog.warn(.config, "OpenUsage import: cannot read \(url.lastPathComponent), leaving it out: \(error.localizedDescription)")
            return nil
        }
    }

    private static func read(_ url: URL) -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            AppLog.warn(.config, "OpenUsage import: cannot read \(url.lastPathComponent), leaving it out: \(error.localizedDescription)")
            return nil
        }
    }

    private struct SavedKey: Decodable {
        let apiKey: String
    }
}
