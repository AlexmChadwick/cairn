import AppKit
import SwiftUI

@MainActor
enum MenuBarStripRenderer {
    static func image(for content: MenuBarContent) -> NSImage? {
        if content.style == .bars { return barsImage(for: content) }
        guard !content.isEmpty else { return content.updateAvailable ? appIconWithUpdateDot : nil }
        let renderer = ImageRenderer(content: MenuBarTextStrip(content: content))
        renderer.scale = 2
        guard let rendered = renderer.cgImage else { return nil }
        let cgImage = trimmedToVisibleContent(rendered) ?? rendered
        let image = NSImage(
            cgImage: cgImage,
            size: NSSize(width: CGFloat(cgImage.width) / renderer.scale, height: CGFloat(cgImage.height) / renderer.scale)
        )
        image.isTemplate = true
        image.accessibilityDescription = content.accessibilityText
        return image
    }

    /// One icon of one bar per shown limit that has a bound, capped at five, or the app icon's
    /// fallback when none do. A used-up limit keeps its slot as an empty track. Never pads empty rows.
    static func barsImage(for content: MenuBarContent) -> NSImage? {
        let bars = content.bars
        guard !bars.isEmpty else { return content.updateAvailable ? appIconWithUpdateDot : nil }
        let renderer = ImageRenderer(content: MenuBarBarsStrip(bars: bars, updateAvailable: content.updateAvailable))
        renderer.scale = 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = content.accessibilityText
        return image
    }

    static var appIcon: NSImage {
        let icon = ProviderMarks.image(for: "cairn", side: 18, inset: 0.08)
        icon.accessibilityDescription = "Cairn"
        return icon
    }

    /// The app icon at the same size with a dot in its top-right corner, cut out of the mark so the two
    /// never touch.
    static var appIconWithUpdateDot: NSImage {
        let icon = appIcon
        let image = NSImage(size: icon.size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            icon.draw(in: rect)
            let dot = CGRect(x: rect.maxX - 5, y: rect.maxY - 5, width: 5, height: 5)
            context.setBlendMode(.clear)
            context.fillEllipse(in: dot.insetBy(dx: -1, dy: -1))
            context.setBlendMode(.normal)
            context.setFillColor(.black)
            context.fillEllipse(in: dot)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Cairn, update available"
        return image
    }

    nonisolated static func trimmedToVisibleContent(_ image: CGImage) -> CGImage? {
        guard let bounds = visibleBounds(of: image) else { return nil }
        return image.cropping(to: bounds)
    }

    nonisolated static func visibleBounds(of image: CGImage) -> CGRect? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var alpha = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(
            data: &alpha, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where alpha[row + x] != 0 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}

private struct MenuBarTextStrip: View {
    let content: MenuBarContent

    var body: some View {
        HStack(spacing: 11) {
            ForEach(content.items) { item in
                HStack(spacing: 4) {
                    glyph(item.provider.icon)
                        .overlay(alignment: .bottomTrailing) {
                            if let badge = item.provider.badge {
                                AccountBadge(text: badge)
                                    .offset(x: AccountBadge.overhang.width, y: AccountBadge.overhang.height)
                            }
                        }
                        .compositingGroup()
                        // The renderer draws only inside layout bounds, so reserve the badge's overhang
                        // (vertically on both sides, keeping the mark centred on its values) or it is cut off.
                        .padding(.trailing, item.provider.badge == nil ? 0 : AccountBadge.overhang.width)
                        .padding(.vertical, item.provider.badge == nil ? 0 : AccountBadge.overhang.height)
                    labelledValue(item)
                }
            }
            if content.overflow > 0 {
                overflowCount(content.overflow)
            }
            if content.updateAvailable {
                Image(nsImage: MenuBarStripRenderer.appIconWithUpdateDot)
                    .renderingMode(.template)
            }
        }
        .foregroundStyle(.black)
        .monospacedDigit()
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .fixedSize()
        .compositingGroup()
    }

    private func labelledValue(_ item: MenuBarContent.Item) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(item.shortLabel)
                .font(.system(size: 9, weight: .medium))
            Text(item.value)
                .font(.system(size: 11, weight: .bold))
        }
        .fixedSize()
    }

    private func overflowCount(_ count: Int) -> some View {
        Text("+\(count)")
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(Capsule().fill(Color.black.opacity(0.16)))
    }

    private static let glyphSide: CGFloat = 16

    private func glyph(_ icon: String) -> some View {
        Image(nsImage: ProviderMarks.image(for: icon, side: Self.glyphSide, inset: 0.04))
            .renderingMode(.template)
            .foregroundStyle(Color.black)
    }
}

private struct MenuBarBarsStrip: View {
    let bars: [Double]
    let updateAvailable: Bool

    var body: some View {
        HStack(spacing: 6) {
            MenuBarBars(fractions: bars, side: 18)
            if updateAvailable {
                Image(nsImage: MenuBarStripRenderer.appIconWithUpdateDot)
                    .renderingMode(.template)
            }
        }
        .foregroundStyle(.black)
        .fixedSize()
    }
}

/// One to five horizontal usage bars in a square: track 0.16, fill 1.0, and remainder 0.24 opacity in
/// black so the template tints them, with a rounded leading edge and a near-full tail. Row count
/// matches the metric count (no empty padding). Rows use equal gaps and sit vertically centered.
private struct MenuBarBars: View {
    let fractions: [Double]
    let side: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(into: &context, size: size)
        }
        .frame(width: side, height: side)
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        let layout = MenuBarBarsLayout.metrics(side: size.width, count: fractions.count)
        let n = layout.count
        let pad = layout.pad
        let gap = layout.gap
        let trackH = layout.trackH
        let yOffset = layout.yOffset
        let trackX = pad
        let trackW = size.width - 2 * pad
        // Pill caps: radius is half the thickness, capped so a short fill still fits.
        let rx = max(1, min(trackH / 2, trackW / 2))

        for i in 0..<n {
            let y = yOffset + CGFloat(i) * (trackH + gap)
            let trackRect = CGRect(x: trackX, y: y, width: trackW, height: trackH)
            let trackPath = Path(roundedRect: trackRect, cornerRadius: rx)
            context.fill(trackPath, with: .color(.black.opacity(0.16)))

            let fill = MenuBarBarGeometry.fill(trackW: trackW, fraction: i < fractions.count ? fractions[i] : 0)
            if fill.fillW > 0 {
                // Clip fill (and any remainder) to the track so antialiased rounded
                // edges cannot paint a vertical seam against the track underneath.
                context.drawLayer { layer in
                    layer.clip(to: trackPath)
                    layer.fill(
                        Path(CGRect(x: trackX, y: y, width: fill.fillW, height: trackH)),
                        with: .color(.black)
                    )
                    if fill.remainderW > 0, let dividerX = fill.dividerX {
                        layer.fill(
                            Path(CGRect(x: trackX + dividerX, y: y, width: fill.remainderW, height: trackH)),
                            with: .color(.black.opacity(0.24))
                        )
                    }
                }
            }
        }
    }

}

/// Row height and vertical placement for the Bars icon. One metric is a horizontal pill about
/// half the padded height, still thicker than two rows; two through five share the padded height
/// with equal gaps. Leftover points after rounding are split above and below so two- and four-row
/// stacks sit on the optical center.
enum MenuBarBarsLayout {
    struct Metrics: Equatable {
        var count: Int
        var pad: CGFloat
        var gap: CGFloat
        var trackH: CGFloat
        var yOffset: CGFloat
        var paddedHeight: CGFloat
        var stackHeight: CGFloat
    }

    static func metrics(side: CGFloat, count: Int) -> Metrics {
        let n = max(1, min(MenuBarContent.maxBars, count))
        let pad = max(1, (side * 0.08).rounded())
        let gap = max(1, (side * 0.03).rounded())
        let paddedHeight = max(1, side - 2 * pad)
        let trackH: CGFloat
        if n == 1 {
            // A full-height single row reads as a rounded toggle, not a usage bar.
            // Keep it thicker than two rows, but cap it so the pill stays horizontal.
            let twoRowH = max(1, ((paddedHeight - gap) / 2).rounded(.down))
            let capped = max(twoRowH + 1, (paddedHeight * 0.55).rounded())
            trackH = min(paddedHeight * 0.6, capped)
        } else {
            let layoutN = CGFloat(n)
            trackH = max(1, ((paddedHeight - (layoutN - 1) * gap) / layoutN).rounded(.down))
        }
        let stackHeight = CGFloat(n) * trackH + CGFloat(max(0, n - 1)) * gap
        let leftover = max(0, paddedHeight - stackHeight)
        // Split leftover above and below (odd leftover: one more below) for optical center at 2 and 4.
        let topSlack = (leftover / 2).rounded(.down)
        let yOffset = pad + topSlack
        return Metrics(
            count: n, pad: pad, gap: gap, trackH: trackH, yOffset: yOffset,
            paddedHeight: paddedHeight, stackHeight: stackHeight
        )
    }
}

/// The Bars icon's fill math: near-full bars keep a visible tail and the remainder never shrinks out of sight.
enum MenuBarBarGeometry {
    struct Fill: Equatable {
        let fillW: CGFloat
        let remainderW: CGFloat
        let dividerX: CGFloat?
    }

    /// Quantizes a near-full bar (over 70%, under 100%) by its remainder in 15% steps, so it never reads as full.
    static func visualFraction(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0 }
        let clamped = min(1, max(0, fraction))
        if clamped > 0.7, clamped < 1 {
            let remainder = 1 - clamped
            let quantized = min(1, (remainder / 0.15).rounded(.up) * 0.15)
            return max(0, 1 - quantized)
        }
        return clamped
    }

    static func fill(trackW: CGFloat, fraction: Double) -> Fill {
        guard fraction.isFinite, fraction > 0 else { return Fill(fillW: 0, remainderW: 0, dividerX: nil) }
        let visual = visualFraction(fraction)
        if visual >= 1 { return Fill(fillW: trackW, remainderW: 0, dividerX: nil) }
        let minVisible = max(4, (trackW * 0.2).rounded())
        let maxFillW = max(1, trackW - minVisible)
        let fillW = max(1, min(maxFillW, (trackW * CGFloat(visual)).rounded()))
        let trueRemainder = trackW - fillW
        let remainderW = min(trackW - 1, max(trueRemainder, minVisible))
        return Fill(fillW: fillW, remainderW: remainderW, dividerX: trackW - remainderW)
    }
}
