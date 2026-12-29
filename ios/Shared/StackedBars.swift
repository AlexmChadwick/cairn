import SwiftUI

enum WidgetPrivacy {
    /// Spend, token counts, and usage bars redact on every family, including StandBy.
    static let redactsUsage = true
    static let hiddenLabel = "Usage hidden"
}

/// ImageRenderer does not always publish `redactionReasons`, so snapshot tests and
/// privacy-sensitive previews set this flag explicitly. Live widgets still follow
/// the system redaction environment.
private struct CairnForceRedactedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var cairnForceRedacted: Bool {
        get { self[CairnForceRedactedKey.self] }
        set { self[CairnForceRedactedKey.self] = newValue }
    }
}

/// Up to five horizontal usage bars in a square, the same geometry as the Mac Bars menu icon.
/// A zero fraction keeps its slot as an empty track. Under redaction the fills disappear and
/// every track is a neutral placeholder, so no percent pattern remains.
struct StackedBars: View {
    var fractions: [Double]
    var primary: Color = .primary
    var accessibilityLabel: String?
    /// A single row meter that fills the view’s height, used next to a text row.
    var fillsHeight: Bool = false

    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.cairnForceRedacted) private var forceRedacted
    @Environment(\.colorSchemeContrast) private var contrast

    private var isRedacted: Bool { forceRedacted || !redactionReasons.isEmpty }

    var body: some View {
        Canvas { context, size in
            draw(into: &context, size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRedacted ? WidgetPrivacy.hiddenLabel : (accessibilityLabel ?? "Usage bars"))
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return }
        let shown = BarGeometry.capped(fractions)
        let n = max(1, shown.count)
        let wideRow = fillsHeight || (n == 1 && size.width >= size.height * 2)
        let pad = wideRow ? 0 : max(1, (size.width * 0.08).rounded())
        // Match the Mac Bars icon gap (3% of width) so Home Screen stacks share its geometry.
        let gap = wideRow ? 0 : max(1, (size.width * 0.03).rounded())
        let trackX = pad
        let trackW = max(1, size.width - 2 * pad)
        let trackH: CGFloat
        let yOffset: CGFloat
        if wideRow {
            trackH = max(2, size.height - 2 * pad)
            yOffset = pad
        } else {
            let layoutN = CGFloat(n)
            let paddedHeight = max(1, size.height - 2 * pad)
            trackH = max(2, ((paddedHeight - (layoutN - 1) * gap) / layoutN).rounded(.down))
            let total = CGFloat(n) * trackH + CGFloat(max(0, n - 1)) * gap
            let leftover = max(0, paddedHeight - total)
            let topSlack = (leftover / 2).rounded(.down)
            yOffset = pad + topSlack
        }
        let radius = max(1, (trackH / 2).rounded(.down))
        let trackColor = primary.opacity(isRedacted ? 0.22 : (contrast == .increased ? 0.28 : 0.16))

        for index in 0..<n {
            let y = yOffset + CGFloat(index) * (trackH + gap)
            let rect = CGRect(x: trackX, y: y, width: trackW, height: trackH)
            let track = Path(roundedRect: rect, cornerRadius: radius)
            context.fill(track, with: .color(trackColor))
            guard !isRedacted else { continue }
            let fraction = index < shown.count ? shown[index] : 0
            let fill = BarGeometry.fill(trackW: trackW, fraction: fraction, quantizeTail: !wideRow)
            if fill.fillW > 0 {
                var clipped = context
                clipped.clip(to: track)
                let fillRect = CGRect(x: trackX, y: y, width: fill.fillW, height: trackH)
                clipped.fill(Path(roundedRect: fillRect, cornerRadius: radius), with: .color(primary))
            }
        }
    }
}
