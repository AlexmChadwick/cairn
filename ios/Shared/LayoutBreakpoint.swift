import CoreGraphics
import Foundation
import SwiftUI

/// How the companion lays out. Posture changes pane placement. It does not invent a second app.
enum DuoLayout: String, Equatable, Sendable {
    /// Outer display, and a Split View slot too narrow for two panes.
    case compact
    /// Inner display, flat. Two columns.
    case regular
    /// Book fold: a vertical division. Summary and detail sit on either side.
    case book
    /// Tabletop fold: a horizontal division. Totals above, controls below.
    case tabletop
}

/// Signals the view reads from the scene. No device pixel sizes.
struct LayoutSignal: Equatable, Sendable {
    enum WidthClass: Equatable, Sendable {
        case compact
        case regular
    }

    var horizontalSizeClass: WidthClass
    var width: CGFloat
    var height: CGFloat
    /// The active division region’s size, or nil when the fold is not dividing the scene.
    var activeDivisionWidth: CGFloat?
    var activeDivisionHeight: CGFloat?
    /// True when a division exists even if inactive, so a grid can keep an even column count.
    var divisionPresent: Bool

    var activeDivision: (width: CGFloat, height: CGFloat)? {
        guard let activeDivisionWidth, let activeDivisionHeight else { return nil }
        guard activeDivisionWidth > 0 || activeDivisionHeight > 0 else { return nil }
        return (activeDivisionWidth, activeDivisionHeight)
    }
}

enum LayoutBreakpoint {
    /// Two readable columns. A narrower scene, including a Split View half, uses one column.
    static let minimumPane: CGFloat = 280

    static func layout(_ signal: LayoutSignal) -> DuoLayout {
        #if DEBUG
        if let forced = CairnDebugLaunch.layout { return forced }
        #endif
        if let division = signal.activeDivision {
            if signal.horizontalSizeClass == .regular, division.width > division.height {
                return .tabletop
            }
            return .book
        }
        if signal.horizontalSizeClass == .compact { return .compact }
        if signal.width > 0, signal.width < minimumPane * 2 { return .compact }
        return .regular
    }

    /// Prefer an even count when a division is present so a fold can land on a gutter.
    /// A single column stays one: there is no gutter to protect.
    static func columnCount(width: CGFloat, divisionPresent: Bool, column: CGFloat = 168) -> Int {
        guard width > 0, column > 0 else { return 1 }
        let fit = max(1, Int((width / column).rounded(.down)))
        guard divisionPresent, fit > 1, fit % 2 == 1 else { return fit }
        return fit - 1
    }

    /// Keeps the Mac the person was reading when the device folds, and falls back when it is gone.
    static func resolvedSelection(_ selected: String?, in ids: [String]) -> String? {
        if let selected, ids.contains(selected) { return selected }
        return ids.first
    }

    /// Book and flat regular layouts sit side by side. Tabletop stacks summary over controls.
    static func arrangementAxis(for layout: DuoLayout) -> Axis.Set {
        switch layout {
        case .tabletop: .vertical
        case .compact, .regular, .book: .horizontal
        }
    }
}

/// The Across Your Macs title rests in the same place when the device is closed and when it is
/// flat. It shifts a few points only while the hinge is partly open, and not at all with Reduce Motion.
enum HingeNudge {
    static let peak: CGFloat = 4

    static func titleOffset(degrees: Double?, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion, let degrees, degrees.isFinite else { return 0 }
        let openness = min(max(degrees / 180, 0), 1)
        let lift = openness <= 0.5 ? openness * 2 : (1 - openness) * 2
        return CGFloat(lift) * peak
    }
}
