import Charts
import SwiftUI

struct AggregateHeader: View {
    var combined: CombinedUsage
    var columns: Int
    var hingeOffset: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Across Your Macs")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CairnStyle.caption)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .offset(y: hingeOffset)

            LazyVGrid(columns: grid, spacing: 12) {
                tile("Today", day: combined.today)
                tile("Yesterday", day: combined.yesterday)
                spanTile
            }

            if combined.trend.count > 1, !typeSize.isAccessibilitySize {
                Chart(Array(combined.trend.enumerated()), id: \.element.id) { index, day in
                    BarMark(x: .value("Day", index), y: .value("Tokens", day.tokens))
                        .foregroundStyle(Color.accentColor.gradient)
                        .accessibilityLabel(UsageFormat.dayLabel(day.date))
                        .accessibilityValue("\(UsageFormat.tokens(day.tokens)) tokens")
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 56)
                .accessibilityLabel("Usage over the last 30 days")
            }
        }
        .padding(14)
        .modifier(AggregateChrome())
    }

    private var resolvedColumns: Int {
        AggregateColumns.count(proposed: columns, accessibilitySize: typeSize.isAccessibilitySize)
    }

    private var grid: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12), count: resolvedColumns)
    }

    private var valueLineLimit: Int { typeSize.isAccessibilitySize ? 4 : 2 }

    private func tile(_ title: String, day: CombinedUsage.Day?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(CairnStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
            if let day {
                Text(primary(day))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(valueLineLimit)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.numericText())
                if let caption = secondary(day) {
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(CairnStyle.caption)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(WidgetFormat.noData)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(CairnStyle.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var spanTile: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(WidgetFormat.last30)
                .font(.caption)
                .foregroundStyle(CairnStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
            if combined.last30Spend == nil, combined.last30Tokens <= 0 {
                Text(WidgetFormat.noData)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(CairnStyle.caption)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(last30Primary)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(valueLineLimit)
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.85)
                    .fixedSize(horizontal: false, vertical: true)
                if combined.last30Spend != nil, combined.last30Tokens > 0 {
                    Text("\(UsageFormat.tokens(combined.last30Tokens)) tokens")
                        .font(.caption2)
                        .foregroundStyle(CairnStyle.caption)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var last30Primary: String {
        if let spend = combined.last30Spend { return UsageFormat.dollars(spend) }
        return "\(UsageFormat.tokens(combined.last30Tokens)) tokens"
    }

    private func primary(_ day: CombinedUsage.Day) -> String {
        if let spend = day.spend { return UsageFormat.dollars(spend) }
        return "\(UsageFormat.tokens(day.tokens)) tokens"
    }

    private func secondary(_ day: CombinedUsage.Day) -> String? {
        guard day.spend != nil, day.tokens > 0 else { return nil }
        return "\(UsageFormat.tokens(day.tokens)) tokens"
    }
}

private struct AggregateChrome: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if AggregateSurface.usesSolid(reduceTransparency: reduceTransparency, increaseContrast: contrast == .increased) {
            content
                .background(
                    Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: CairnTheme.cardRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: CairnTheme.cardRadius, style: .continuous)
                        .strokeBorder(Color(.separator), lineWidth: contrast == .increased ? 1 : 0.5)
                }
        } else {
            content.glassEffect(in: .rect(cornerRadius: CairnTheme.cardRadius))
        }
    }
}

#if DEBUG
#Preview("Across Your Macs") {
    let result = SampleUsage.fetchResult(now: Date(), timeZone: .current)
    return AggregateHeader(combined: result.combined, columns: 3, hingeOffset: 0)
        .padding()
}
#endif
