import SwiftUI

/// sRGB channels in 0...1. Shared by the severity palette and provider marks so tests can
/// check contrast without rendering.
struct SRGB: Equatable, Sendable {
    var r, g, b: Double

    var color: Color { Color(red: r, green: g, blue: b) }
}

enum ContrastRatio {
    static func luminance(_ color: SRGB) -> Double {
        func linear(_ channel: Double) -> Double {
            let c = channel.isFinite ? min(max(channel, 0), 1) : 0
            if c <= 0.04045 { return c / 12.92 }
            return pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
    }

    static func ratio(_ foreground: SRGB, on background: SRGB) -> Double {
        let left = luminance(foreground)
        let right = luminance(background)
        let lighter = max(left, right)
        let darker = min(left, right)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// Text and icon colors that hold 4.5:1 for text and 3:1 for the same swatch used as a bar.
/// System orange, red, and green do not, on white or on the dark elevated surface.
enum SeverityPalette {
    static let textMinimum = 4.5
    static let lightCard = SRGB(r: 0.95, g: 0.95, b: 0.97)
    static let darkElevated = SRGB(r: 0.11, g: 0.11, b: 0.12)

    static func warning(dark: Bool) -> SRGB {
        dark ? SRGB(r: 1, g: 0.584, b: 0) : SRGB(r: 194.0 / 255, g: 65.0 / 255, b: 12.0 / 255)
    }

    static func critical(dark: Bool) -> SRGB {
        dark ? SRGB(r: 1, g: 0.451, b: 0.408) : SRGB(r: 185.0 / 255, g: 28.0 / 255, b: 28.0 / 255)
    }

    static func positive(dark: Bool) -> SRGB {
        dark ? SRGB(r: 48.0 / 255, g: 209.0 / 255, b: 88.0 / 255) : SRGB(r: 20.0 / 255, g: 118.0 / 255, b: 56.0 / 255)
    }

    static func text(for severity: MeterSeverity, dark: Bool) -> Color {
        switch severity {
        case .normal: Color.accentColor
        case .warning: warning(dark: dark).color
        case .critical: critical(dark: dark).color
        }
    }
}

/// Provider glyphs drawn on a 16% wash of the brand color. The wash stays the brand color.
/// The glyph steps toward black or white until it clears 3:1 on that wash.
enum MarkContrast {
    static let washOpacity = 0.16
    static let minimumRatio = 3.0
    static let lightSurface = SeverityPalette.lightCard
    static let darkSurface = SeverityPalette.darkElevated

    static func glyph(_ base: SRGB, dark: Bool) -> SRGB {
        let surface = dark ? darkSurface : lightSurface
        let fill = mix(base, onto: surface, amount: washOpacity)
        let towardBlack = ContrastRatio.luminance(base) < ContrastRatio.luminance(surface)
        let toward = towardBlack ? SRGB(r: 0, g: 0, b: 0) : SRGB(r: 1, g: 1, b: 1)
        var glyph = base
        for _ in 0..<16 {
            if ContrastRatio.ratio(glyph, on: fill) >= minimumRatio { return glyph }
            glyph = SRGB(
                r: glyph.r + (toward.r - glyph.r) * 0.15,
                g: glyph.g + (toward.g - glyph.g) * 0.15,
                b: glyph.b + (toward.b - glyph.b) * 0.15
            )
        }
        return glyph
    }

    static func mix(_ color: SRGB, onto surface: SRGB, amount: Double) -> SRGB {
        let t = amount.isFinite ? min(max(amount, 0), 1) : 0
        func blend(_ c: Double, _ s: Double) -> Double {
            (c.isFinite ? c : 0) * t + (s.isFinite ? s : 0) * (1 - t)
        }
        return SRGB(
            r: blend(color.r, surface.r),
            g: blend(color.g, surface.g),
            b: blend(color.b, surface.b)
        )
    }
}

/// Across Your Macs is glass by default. Reduce Transparency and Increase Contrast ask for a solid fill.
enum AggregateSurface {
    static func usesSolid(reduceTransparency: Bool, increaseContrast: Bool) -> Bool {
        reduceTransparency || increaseContrast
    }
}
