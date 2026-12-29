import Foundation

enum MetricFormatter {
    enum Style {
        case tray
        case row
    }

    private static let locale = Locale(identifier: "en_US")

    /// `countFractionDigits` is how many decimals a count under 1,000 may show, without trailing zeros.
    static func number(
        _ value: Double, kind: MetricKind, style: Style, currencyCode: String? = nil, countFractionDigits: Int = 1
    ) -> String {
        switch kind {
        case .percent:
            return "\(Int(ProviderParse.clampPercent(value).rounded()))%"
        case .dollars:
            let code = currencyCode ?? "USD"
            let symbol = Locale(identifier: "en_US@currency=\(code)").currencySymbol ?? code
            if abs(value) >= 1000 {
                return symbol + value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(locale))
            }
            switch style {
            case .tray:
                let digits = value != 0 && abs(value) < 1 ? 2 : 0
                return symbol + value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
            case .row:
                let whole = (value * 100).rounded().truncatingRemainder(dividingBy: 100) == 0
                return value.formatted(.currency(code: code).precision(.fractionLength(whole ? 0 : 2)).locale(locale))
            }
        case .count:
            // With more than one decimal, 999.995 rounds up to 1,000 and reads as compact like 1,000 does.
            let scale = pow(10, Double(countFractionDigits))
            let reachesCompact = countFractionDigits > 1 && abs((value * scale).rounded() / scale) >= 1000
            if abs(value) >= 1000 || reachesCompact {
                return value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(locale))
            }
            return value.formatted(.number.precision(.fractionLength(0...countFractionDigits)).locale(locale))
        }
    }

    static func string(for value: MetricValue, style: Style, countFractionDigits: Int = 1) -> String {
        let text = number(value.number, kind: value.kind, style: style, currencyCode: value.currencyCode, countFractionDigits: countFractionDigits)
        guard let label = value.label, !label.isEmpty else { return text }
        return "\(text) \(label)"
    }
}
