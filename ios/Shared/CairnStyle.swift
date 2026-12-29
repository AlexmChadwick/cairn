import SwiftUI
import UIKit

enum CairnStyle {
    /// Caption and supporting text. Tuned to stay at least 4.5:1 on the aggregate card fill
    /// and the light widget backdrop, which system `.secondary` does not. Stronger under Increase Contrast.
    static let caption = primary(opacity: 0.64, increased: 0.80)

    /// The primary label color at one opacity, or a stronger one when Increase Contrast is on.
    static func primary(opacity: Double, increased: Double) -> Color {
        Color(UIColor { traits in
            let alpha = traits.accessibilityContrast == .high ? increased : opacity
            return UIColor.label.resolvedColor(with: traits).withAlphaComponent(alpha)
        })
    }
}
