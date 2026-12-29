import SwiftUI

extension MeterSeverity {
    /// Bar and ring fill. Matches the text color so the number and the meter stay one hue.
    func color(dark: Bool) -> Color {
        SeverityPalette.text(for: self, dark: dark)
    }
}

enum CairnTheme {
    static let meterTrack = CairnStyle.primary(opacity: 0.10, increased: 0.24)
    static let paceMark = CairnStyle.primary(opacity: 0.55, increased: 0.80)
    static let unselectedFill = CairnStyle.primary(opacity: 0.04, increased: 0.12)
    static let cardRadius: CGFloat = 18
    static let caption = CairnStyle.caption

    static func card<S: Shape>(_ shape: S) -> some View {
        shape.fill(.background)
    }
}

extension View {
    func cairnCard() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: CairnTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CairnTheme.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
    }
}
