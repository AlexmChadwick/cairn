import Foundation

/// Short labels for the bars widget. Colliding stems such as two "Weekly" rows
/// are disambiguated with the provider name ("Claude Weekly").
enum BarName {
    static func stem(title: String) -> String {
        if title.localizedCaseInsensitiveContains("fast") { return "Fast" }
        if let first = title.split(separator: " ").first { return String(first) }
        return title
    }

    static func shortName(
        title: String,
        providerName: String,
        among: [(title: String, providerName: String)],
        alwaysProvider: Bool = false
    ) -> String {
        let stem = stem(title: title)
        let colliding = among.filter { self.stem(title: $0.title).caseInsensitiveCompare(stem) == .orderedSame }.count > 1
        if (alwaysProvider || colliding), !stem.localizedCaseInsensitiveContains(providerName) {
            return "\(providerName) \(stem)"
        }
        return stem
    }
}
