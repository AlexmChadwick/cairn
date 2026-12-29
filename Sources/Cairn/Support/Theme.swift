import SwiftUI
import AppKit

enum Theme {
    static let iconGray = AnyShapeStyle(.secondary)

    static func severityColor(_ severity: WidgetData.MeterSeverity) -> Color {
        switch severity {
        case .normal: return Color(nsColor: .systemBlue)
        case .warning: return Color(nsColor: .systemOrange)
        case .critical: return Color(nsColor: .systemRed)
        }
    }

    /// Light-mode text for a warning or critical figure. The default pair is the panel's ordinary
    /// look. Increase Contrast uses a darker pair so the same words clear 4.5:1 on white and on a
    /// light card. Dark mode stays on the system colours either way.
    static func severityTextNSColor(_ severity: WidgetData.MeterSeverity, increasesContrast: Bool = false) -> NSColor {
        switch severity {
        case .normal:
            .systemBlue
        case .warning:
            increasesContrast
                ? NSColor(red: 0.45, green: 0.22, blue: 0, alpha: 1)
                : NSColor(red: 0.7, green: 0.37, blue: 0, alpha: 1)
        case .critical:
            increasesContrast
                ? NSColor(red: 0.62, green: 0, blue: 0.05, alpha: 1)
                : NSColor(red: 0.84, green: 0, blue: 0.08, alpha: 1)
        }
    }

    /// The severity colors darkened enough to read as small text on a light panel.
    static func severityTextColor(_ severity: WidgetData.MeterSeverity, increasesContrast: Bool = false) -> Color {
        switch severity {
        case .normal: severityColor(.normal)
        case .warning:
            adaptive(light: severityTextNSColor(.warning, increasesContrast: increasesContrast), dark: .systemOrange)
        case .critical:
            adaptive(light: severityTextNSColor(.critical, increasesContrast: increasesContrast), dark: .systemRed)
        }
    }

    static let notice = AnyShapeStyle(severityColor(.warning))

    /// Whether text drawn on a filled severity badge is black. White fails contrast on the warning orange.
    static func badgeTextIsDark(_ severity: WidgetData.MeterSeverity) -> Bool { severity == .warning }

    static let positive = AnyShapeStyle(Color(nsColor: .systemGreen))

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 6
        static let m: CGFloat = 8
        static let l: CGFloat = 10
        static let xl: CGFloat = 12
        static let xxl: CGFloat = 14
    }

    /// The same system colours Settings' grouped `Form` uses, so every screen matches it.
    static let panelBody = Color(nsColor: .windowBackgroundColor)
    static let cardFill = Color(nsColor: .quaternarySystemFill)
    static let hairline = adaptive(
        light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.06),
        highContrastLight: NSColor(white: 0, alpha: 0.28), highContrastDark: NSColor(white: 1, alpha: 0.32)
    )
    static let meterTrack = adaptive(
        light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.12),
        highContrastLight: NSColor(white: 0, alpha: 0.22), highContrastDark: NSColor(white: 1, alpha: 0.28)
    )
    static let paceMark = Color.primary.opacity(0.55)
    static let skeleton = adaptive(
        light: NSColor(white: 0, alpha: 0.075), dark: NSColor(white: 1, alpha: 0.086),
        highContrastLight: NSColor(white: 0, alpha: 0.16), highContrastDark: NSColor(white: 1, alpha: 0.18)
    )

    static let controlFill = adaptive(
        light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 1, alpha: 0.1),
        highContrastLight: NSColor(white: 0, alpha: 0.14), highContrastDark: NSColor(white: 1, alpha: 0.22)
    )
    static let segmentThumb = adaptive(light: .white, dark: NSColor(white: 1, alpha: 0.18))
    /// The thumb over the system backdrop: an opaque white thumb reads as a pasted-on chip over
    /// translucent material in light mode, so it lets a little of the material through.
    static let segmentThumbOverMaterial = adaptive(
        light: NSColor(white: 1, alpha: 0.9), dark: NSColor(white: 1, alpha: 0.18), highContrastLight: .white
    )

    static func segmentThumb(over backdrop: PopoverBackdrop) -> Color {
        backdrop == .system ? segmentThumbOverMaterial : segmentThumb
    }

    /// Light and dark colors, each with an optional stronger pair for Increase Contrast, which AppKit
    /// reports as its own appearances.
    private static func adaptive(
        light: NSColor, dark: NSColor, highContrastLight: NSColor? = nil, highContrastDark: NSColor? = nil
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua, .aqua, .darkAqua,
            ])
            if match == .accessibilityHighContrastDarkAqua { return highContrastDark ?? dark }
            if match == .accessibilityHighContrastAqua { return highContrastLight ?? light }
            return match == .darkAqua ? dark : light
        })
    }

    static let cardCornerRadius: CGFloat = 12

    static var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
    }
}

extension View {
    func cardSurface() -> some View {
        modifier(CardSurfaceModifier())
    }

    func liftedRowSurface() -> some View {
        cardSurface()
            .overlay { Theme.cardShape.strokeBorder(.separator, lineWidth: 0.5) }
    }

    /// A grouped form laid out inline in a sheet or a popover screen: sized to its rows instead of
    /// scrolling, and without the extra vertical margin the form adds around itself when it fills a
    /// window.
    func inlineGroupedForm() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, -16)
    }
}

private struct CardSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.background {
            Theme.cardShape
                .fill(Theme.cardFill)
                .overlay { Theme.cardShape.strokeBorder(Theme.hairline, lineWidth: 0.5) }
        }
    }
}
