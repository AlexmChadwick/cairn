import CoreGraphics

/// The dashboard's vertical rhythm. Regular is the default layout; Compact (Settings > Display >
/// Compact Layout) tightens the gaps on the same `Theme.Spacing` scale so more accounts fit without
/// scrolling. Fonts and column widths are the same in both, so text stays as legible and the metric
/// columns stay aligned.
struct DashboardDensity: Equatable, Sendable {
    let isCompact: Bool
    /// A provider's name above its card.
    let headerHeight: CGFloat
    /// Between a provider's name and its card.
    let headerGap: CGFloat
    let cardTopPadding: CGFloat
    let cardBottomPadding: CGFloat
    /// Between one provider's card and the next provider's name.
    let sectionSpacing: CGFloat
    /// Between two accounts in one card.
    let accountSpacing: CGFloat
    /// Between an account's name and its first row.
    let captionGap: CGFloat
    /// A metric row's minimum height. The 12-point text and 9-point bar fit inside either.
    let rowHeight: CGFloat
    /// A Priority row: its 32-point ring and two lines of text fit inside either.
    let priorityRowHeight: CGFloat
    /// Between Priority's sections.
    let prioritySectionSpacing: CGFloat

    static let regular = DashboardDensity(
        isCompact: false,
        headerHeight: 24,
        headerGap: 4,          // Theme.Spacing.xs
        cardTopPadding: 8,     // Theme.Spacing.m
        cardBottomPadding: 10, // Theme.Spacing.l
        sectionSpacing: 14,    // Theme.Spacing.xxl
        accountSpacing: 8,     // Theme.Spacing.m
        captionGap: 4,         // Theme.Spacing.xs
        rowHeight: 22,
        priorityRowHeight: 46,
        prioritySectionSpacing: 12 // Theme.Spacing.xl
    )

    static let compact = DashboardDensity(
        isCompact: true,
        headerHeight: 20,
        headerGap: 4,          // Theme.Spacing.xs
        cardTopPadding: 6,     // Theme.Spacing.s
        cardBottomPadding: 6,  // Theme.Spacing.s
        sectionSpacing: 8,     // Theme.Spacing.m
        accountSpacing: 4,     // Theme.Spacing.xs
        captionGap: 4,         // Theme.Spacing.xs
        rowHeight: 18,
        priorityRowHeight: 40,
        prioritySectionSpacing: 8 // Theme.Spacing.m
    )

    static func forCompactLayout(_ isEnabled: Bool) -> DashboardDensity {
        isEnabled ? .compact : .regular
    }

    /// Compact moves a provider's only account's name and plan up beside the provider's name, so the
    /// card holds just its rows. An account with no rows keeps its caption in the card, which would
    /// otherwise be empty.
    func mergesCaptionIntoHeader(hasSiblingAccounts: Bool, hasRows: Bool) -> Bool {
        isCompact && !hasSiblingAccounts && hasRows
    }
}
