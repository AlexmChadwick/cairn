import CoreGraphics
import Foundation

/// The Mac Bars icon’s fill math, from `MenuBarBarGeometry`. A near-full bar keeps a visible tail,
/// and a zero fraction draws nothing so a used-up allowance stays an empty track.
enum BarGeometry {
    static let maxBars = 5

    struct Fill: Equatable {
        var fillW: CGFloat
        var remainderW: CGFloat
        var dividerX: CGFloat?
    }

    static func capped(_ fractions: [Double]) -> [Double] {
        Array(fractions.prefix(maxBars))
    }

    /// Quantizes a near-full bar (over 70%, under 100%) by its remainder in 15% steps, so the
    /// compact stacked column never reads as full. Row meters skip this and use the raw fraction.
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

    /// - Parameter quantizeTail: `true` for the compact stacked column (keeps a visible near-full
    ///   tail). `false` for full-width row meters, which draw the raw fraction of the track.
    static func fill(trackW: CGFloat, fraction: Double, quantizeTail: Bool = true) -> Fill {
        guard fraction.isFinite, fraction > 0, trackW > 0, trackW.isFinite else { return Fill(fillW: 0, remainderW: 0, dividerX: nil) }
        if trackW <= 1 { return Fill(fillW: trackW, remainderW: 0, dividerX: nil) }
        if !quantizeTail {
            let clamped = min(1, max(0, fraction))
            if clamped >= 1 { return Fill(fillW: trackW, remainderW: 0, dividerX: nil) }
            let fillW = min(trackW, max(1, (trackW * CGFloat(clamped)).rounded()))
            let remainderW = max(0, trackW - fillW)
            return Fill(fillW: fillW, remainderW: remainderW, dividerX: remainderW > 0 ? fillW : nil)
        }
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
