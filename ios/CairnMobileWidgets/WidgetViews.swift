import Charts
import Foundation
import SwiftUI
import WidgetKit

struct UsageWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.cairnForceRedacted) private var forceRedacted
    @Environment(\.colorScheme) private var scheme
    var entry: UsageEntry
    var familyOverride: WidgetFamily? = nil

    private var family: WidgetFamily { familyOverride ?? environmentFamily }
    private var isRedacted: Bool { forceRedacted || !redactionReasons.isEmpty }
    private var supporting: AnyShapeStyle {
        isLockScreen ? AnyShapeStyle(.secondary) : AnyShapeStyle(CairnStyle.caption)
    }
    #if DEBUG
    var snapshotReferenceDate: Date? = nil
    #endif

    private var clock: Date {
        #if DEBUG
        if let snapshotReferenceDate { return snapshotReferenceDate }
        #endif
        return Date()
    }

    private var staleAge: String? {
        guard entry.stale, let date = entry.usage?.fetchedAt else { return nil }
        return WidgetAge.spoken(from: date, to: clock)
    }
    private var spoken: String {
        entry.accessibility(for: family, isRedacted: isRedacted, staleAge: staleAge)
    }

    var body: some View {
        Group {
            if let usage = entry.usage {
                if isRedacted {
                    // ImageRenderer needs an explicit skeleton for redaction.
                    usageRedactedSkeleton
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken)
                } else if family == .systemMedium {
                    // Keep the chart separate so VoiceOver can still explore its data.
                    medium(usage)
                } else {
                    usageContent(usage)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken)
                }
            } else {
                NoticeView(notice: entry.notice ?? .noRecentUsage, family: family, title: "Cairn")
            }
        }
        .modifier(OptionalRedacted(isOn: isRedacted && entry.usage != nil))
        .dynamicTypeSize(...(isLockScreen ? DynamicTypeSize.xLarge : DynamicTypeSize.xxxLarge))
        .privacySensitive(WidgetPrivacy.redactsUsage && entry.usage != nil)
    }

    /// Gray capsules in place of usage numbers. Live widgets still rely on system
    /// redaction; this path exists so snapshot renders under ImageRenderer match.
    @ViewBuilder
    private var usageRedactedSkeleton: some View {
        switch family {
        case .accessoryInline:
            HStack(spacing: 6) {
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 36, height: 8)
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 48, height: 8)
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 4) {
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 28, height: 6)
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 36, height: 10)
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 4) {
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 40, height: 8)
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 72, height: 8)
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 88, height: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 48, height: 10)
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 64, height: 14)
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 64, height: 14)
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 72, height: 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.secondary.opacity(0.22))
                    .frame(minWidth: 96, maxWidth: 140)
                    .frame(maxHeight: .infinity)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 48, height: 10)
                Spacer(minLength: 0)
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 36, height: 8)
                Capsule().fill(.secondary.opacity(0.35)).frame(width: 72, height: 22)
                Spacer(minLength: 0)
                HStack {
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 40, height: 8)
                    Spacer(minLength: 0)
                    Capsule().fill(.secondary.opacity(0.35)).frame(width: 48, height: 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func usageContent(_ usage: WidgetUsage) -> some View {
        switch family {
        case .accessoryInline: inline(usage)
        case .accessoryCircular: circular(usage)
        case .accessoryRectangular: rectangular(usage)
        default: small(usage)
        }
    }

    private var isLockScreen: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: true
        default: false
        }
    }

    private func inline(_ usage: WidgetUsage) -> some View {
        var today = WidgetFormat.dayValue(usage.today, mode: entry.mode)
        if entry.mode == .tokens, usage.today != nil { today += " tok" }
        return FittingLine(
            lines: WidgetCopy.inlineUsageLines(
                today: today, staleDate: entry.stale ? usage.fetchedAt : nil, now: clock
            ),
            symbol: usage.partial ? "exclamationmark.triangle.fill" : nil
        )
    }

    private func circular(_ usage: WidgetUsage) -> some View {
        let value = WidgetFormat.dayValue(usage.today, mode: entry.mode)
        return ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(verbatim: entry.stale ? WidgetAge.short(from: usage.fetchedAt, to: clock) : "Today")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(supporting)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                ViewThatFits(in: .horizontal) {
                    circularValue(value, .system(.caption, design: .rounded).weight(.bold))
                    circularValue(value, .system(.caption2, design: .rounded).weight(.bold))
                    circularValue(value, .system(size: 9, design: .rounded).weight(.bold))
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func circularValue(_ value: String, _ font: Font) -> some View {
        Text(verbatim: value)
            .font(font)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func rectangular(_ usage: WidgetUsage) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            header("Cairn", usage: usage)
            metricLine(
                title: "Today", short: nil,
                value: WidgetFormat.dayValue(usage.today, mode: entry.mode),
                titleFont: .caption, valueFont: .caption.weight(.semibold)
            )
            metricLine(
                title: WidgetFormat.last30, short: WidgetCopy.last30Short,
                value: WidgetFormat.last30Value(usage, mode: entry.mode),
                titleFont: .caption, valueFont: .caption.weight(.semibold)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func small(_ usage: WidgetUsage) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            header("Cairn", usage: usage)
            Spacer(minLength: 0)
            Text("Today")
                .font(.caption2)
                .foregroundStyle(supporting)
            ViewThatFits(in: .horizontal) {
                todayFigure(WidgetFormat.dayValue(usage.today, mode: entry.mode), .title2)
                todayFigure(WidgetFormat.dayValue(usage.today, mode: entry.mode), .title3)
                todayFigure(WidgetFormat.dayValue(usage.today, mode: entry.mode), .headline)
            }
            Spacer(minLength: 0)
            metricLine(
                title: WidgetFormat.last30, short: WidgetCopy.last30Short,
                value: WidgetFormat.last30Value(usage, mode: entry.mode),
                titleFont: .caption2, valueFont: .caption.weight(.semibold)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ usage: WidgetUsage) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                header("Cairn", usage: usage)
                labeled("Today", WidgetFormat.dayValue(usage.today, mode: entry.mode))
                labeled("Yesterday", WidgetFormat.dayValue(usage.yesterday, mode: entry.mode))
                labeled(WidgetFormat.last30, WidgetFormat.last30Value(usage, mode: entry.mode))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            if usage.trend.count > 1 {
                Chart(Array(usage.trend.enumerated()), id: \.offset) { index, day in
                    BarMark(x: .value("Day", index), y: .value("Tokens", day.tokens))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel(UsageFormat.dayLabel(day.date))
                        .accessibilityValue("\(UsageFormat.tokens(day.tokens)) tokens")
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(minWidth: 96, maxWidth: 140)
                .frame(maxHeight: .infinity)
                .widgetAccentable()
                .accessibilityLabel("Usage over the last 30 days")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func header(_ title: String, usage: WidgetUsage) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .widgetAccentable()
                .lineLimit(1)
            if usage.partial {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(isLockScreen ? AnyShapeStyle(.primary) : AnyShapeStyle(SeverityPalette.warning(dark: scheme == .dark).color))
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            if entry.stale {
                Text(verbatim: WidgetAge.phrase(from: usage.fetchedAt, to: clock))
                    .font(.caption2)
                    .foregroundStyle(supporting)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
    }

    private func todayFigure(_ value: String, _ style: Font.TextStyle) -> some View {
        Text(verbatim: value)
            .font(.system(style).weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func metricLine(title: String, short: String?, value: String, titleFont: Font, valueFont: Font) -> some View {
        HStack(spacing: 0) {
            titleChoice(title, short: short, font: titleFont)
                .foregroundStyle(supporting)
            Spacer(minLength: 4)
            Text(verbatim: value)
                .font(valueFont)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
    }

    @ViewBuilder
    private func titleChoice(_ title: String, short: String?, font: Font) -> some View {
        if let short, short != title {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: title).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Text(verbatim: short).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
        } else {
            Text(verbatim: title).font(font).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption2).foregroundStyle(supporting).lineLimit(1)
            Text(verbatim: value).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct NoticeView: View {
    var notice: WidgetNotice
    var family: WidgetFamily
    var title: String

    private var lockScreen: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: true
        default: false
        }
    }

    private var supporting: AnyShapeStyle {
        lockScreen ? AnyShapeStyle(.secondary) : AnyShapeStyle(CairnStyle.caption)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            FittingLine(lines: WidgetCopy.inlineNoticeLines(title: title, notice: notice))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title), \(notice.text)")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: notice.symbol)
                        .imageScale(.small)
                    ViewThatFits(in: .horizontal) {
                        Text(notice.shortLabel)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(notice.shortLabel)
                            .font(.system(size: 9, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(notice.text)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold)).widgetAccentable()
                Text(notice.text)
                    .font(.caption)
                    .foregroundStyle(supporting)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(notice.text)")
        default:
            VStack(spacing: 6) {
                Image(systemName: notice.symbol)
                    .font(.title3)
                    .foregroundStyle(supporting)
                    .accessibilityHidden(true)
                Text(notice.text)
                    .font(.caption)
                    .foregroundStyle(supporting)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(notice.text)")
        }
    }
}

struct OptionalRedacted: ViewModifier {
    var isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.redacted(reason: .placeholder)
        } else {
            content
        }
    }
}

#Preview("Usage - Small") {
    UsageWidgetView(entry: .sample(), familyOverride: .systemSmall)
        .padding()
}

#Preview("Usage - Medium") {
    UsageWidgetView(entry: .sample(), familyOverride: .systemMedium)
        .padding()
}

#Preview("Usage - Inline") {
    UsageWidgetView(entry: .sample(), familyOverride: .accessoryInline)
        .padding()
}

#Preview("Usage - Circular") {
    UsageWidgetView(entry: .sample(), familyOverride: .accessoryCircular)
        .padding()
}

#Preview("Usage - Rectangular") {
    UsageWidgetView(entry: .sample(), familyOverride: .accessoryRectangular)
        .padding()
}

#Preview("Bars - Small") {
    BarsWidgetView(entry: .sample(), familyOverride: .systemSmall)
        .padding()
}

#Preview("Bars - Medium") {
    BarsWidgetView(entry: .sample(), familyOverride: .systemMedium)
        .padding()
}

#Preview("Bars - Inline") {
    BarsWidgetView(entry: .sample(), familyOverride: .accessoryInline)
        .padding()
}

#Preview("Bars - Circular") {
    BarsWidgetView(entry: .sample(), familyOverride: .accessoryCircular)
        .padding()
}

#Preview("Bars - Rectangular") {
    BarsWidgetView(entry: .sample(), familyOverride: .accessoryRectangular)
        .padding()
}
