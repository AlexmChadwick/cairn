import AppKit
import SwiftUI

enum DashboardGrid {
    static let cardPadding = Theme.Spacing.xl
    // The regular layout's rhythm. Views in the popover read `\.dashboardDensity`, which Compact
    // Layout swaps; pictures (share cards) always use these.
    static let cardTopPadding = DashboardDensity.regular.cardTopPadding
    static let cardBottomPadding = DashboardDensity.regular.cardBottomPadding
    static let headerGap = DashboardDensity.regular.headerGap
    static let sectionSpacing = DashboardDensity.regular.sectionSpacing
    static let accountSpacing = DashboardDensity.regular.accountSpacing
    static let captionGap = DashboardDensity.regular.captionGap
    static let columnGap = Theme.Spacing.m
    static let rowHeight = DashboardDensity.regular.rowHeight
    static let levelHeight: CGFloat = 9
    static let labelWidth: CGFloat = 90
    static let valueWidth: CGFloat = 52
    static let resetWidth: CGFloat = 56
    static let clockResetWidth: CGFloat = 80

    /// A provider's section title, styled like the system's own section headers (Control Center's
    /// Wi-Fi "Known Networks"): small and semibold, drawn in the secondary label color.
    static let headerFont: Font = .system(size: 12, weight: .semibold)
    static let planFont: Font = .system(size: 10, weight: .medium)
    static var planNSFont: NSFont { .systemFont(ofSize: 10, weight: .medium) }
    static let planPadding: CGFloat = 5
    static let captionFont: Font = .system(size: 11, weight: .semibold)

    static let headerHeight = DashboardDensity.regular.headerHeight
    static let captionHeight = NSLayoutManager().defaultLineHeight(for: planNSFont).rounded(.up)
    static let iconSize: CGFloat = 16
}

extension EnvironmentValues {
    /// Compact Layout's tighter rhythm, set by the popover. Anything drawn outside it is regular.
    @Entry var dashboardDensity: DashboardDensity = .regular
}

/// An account's rows, one under the next, or a skeleton row per metric until its first reading.
struct DashboardLineStack<Row: View>: View {
    let account: DashboardAccount
    @ViewBuilder let row: (DashboardLine) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(account.lines) { row($0) }
            if !account.waitingMetricIDs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(account.waitingMetricIDs, id: \.self) { _ in SkeletonMetricRow() }
                }
                .accessibilityElement()
                .accessibilityLabel("Waiting for Usage")
            }
        }
    }
}

/// A metric row's bar, figure, and reset as grey bars in their own columns.
private struct SkeletonMetricRow: View {
    @Environment(\.dashboardDensity) private var density

    var body: some View {
        HStack(spacing: DashboardGrid.columnGap) {
            Capsule().frame(width: 54, height: 8)
                .frame(width: DashboardGrid.labelWidth, alignment: .leading)
            Capsule().frame(height: DashboardGrid.levelHeight)
            Capsule().frame(width: 30, height: 8)
                .frame(width: DashboardGrid.valueWidth, alignment: .trailing)
            Capsule().frame(width: 30, height: 8)
                .frame(width: DashboardGrid.resetWidth, alignment: .trailing)
        }
        .skeleton()
        .frame(height: density.rowHeight)
    }
}
