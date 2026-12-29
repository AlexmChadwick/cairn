import CoreGraphics
import SwiftUI

/// Extra padding needed so content clears an occlusion reserved region that sits inside the view,
/// beyond the safe area the system already applied.
enum OcclusionInsets {
    struct Region: Equatable, Sendable {
        var frame: CGRect
        var margins: EdgeInsets
        var isActive: Bool
    }

    static func extraPadding(viewSize: CGSize, safeArea: EdgeInsets, regions: [Region]) -> EdgeInsets {
        var raw = EdgeInsets()
        let bounds = CGRect(origin: .zero, size: viewSize)
        guard viewSize.width > 0, viewSize.height > 0 else { return raw }
        for region in regions where region.isActive {
            let rect = CGRect(
                x: region.frame.minX - region.margins.leading,
                y: region.frame.minY - region.margins.top,
                width: region.frame.width + region.margins.leading + region.margins.trailing,
                height: region.frame.height + region.margins.top + region.margins.bottom
            )
            let hit = rect.intersection(bounds)
            guard !hit.isNull, !hit.isEmpty else { continue }
            if hit.minX <= 1 { raw.leading = max(raw.leading, hit.maxX) }
            if hit.maxX >= viewSize.width - 1 { raw.trailing = max(raw.trailing, viewSize.width - hit.minX) }
            if hit.minY <= 1 { raw.top = max(raw.top, hit.maxY) }
            if hit.maxY >= viewSize.height - 1 { raw.bottom = max(raw.bottom, viewSize.height - hit.minY) }
        }
        return EdgeInsets(
            top: max(0, raw.top - safeArea.top),
            leading: max(0, raw.leading - safeArea.leading),
            bottom: max(0, raw.bottom - safeArea.bottom),
            trailing: max(0, raw.trailing - safeArea.trailing)
        )
    }
}

enum DashboardTitle {
    /// The split detail titles the selected Mac, or stays empty when none is selected.
    static func detail(deviceName: String?) -> String {
        deviceName ?? ""
    }
}


enum DashboardCopy {
    static let waitingForYourMacs = "Waiting for Your Macs"
    static let publishFromMac = "On a Mac signed into this iCloud account, open Cairn, choose Settings, then General, and turn on Publish to iCloud. Sign-ins stay on the Mac."
}
