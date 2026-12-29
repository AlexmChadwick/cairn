import Foundation
import SwiftUI
import WidgetKit

struct BarsWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    @Environment(\.redactionReasons) private var redactionReasons
    @Environment(\.cairnForceRedacted) private var forceRedacted
    var entry: BarsEntry
    var familyOverride: WidgetFamily? = nil

    private var family: WidgetFamily { familyOverride ?? environmentFamily }
    private var isRedacted: Bool { forceRedacted || !redactionReasons.isEmpty }
    private var isLockScreen: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: true
        default: false
        }
    }
    private var supporting: AnyShapeStyle {
        isLockScreen ? AnyShapeStyle(.secondary) : AnyShapeStyle(CairnStyle.caption)
    }
    private var staleAge: String? {
        guard entry.stale else { return nil }
        return WidgetAge.spoken(from: entry.dataDate, to: Date())
    }
    private var spoken: String {
        if isRedacted, !entry.bars.isEmpty { return WidgetPrivacy.hiddenLabel }
        return entry.accessibility(includingAge: staleAge)
    }

    var body: some View {
        Group {
            if entry.bars.isEmpty {
                NoticeView(notice: entry.notice ?? .allClear, family: family, title: "Cairn")
            } else {
                bars.privacySensitive(WidgetPrivacy.redactsUsage)
            }
        }
        .modifier(OptionalRedacted(isOn: isRedacted && !entry.bars.isEmpty))
        .dynamicTypeSize(...(isLockScreen ? DynamicTypeSize.xLarge : DynamicTypeSize.xxxLarge))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private var bars: some View {
        switch family {
        case .accessoryInline:
            inlineBars
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let bar = primaryBar {
                    VStack(spacing: 1) {
                        FittingWidgetLabels(labels: circularLabels(bar))
                            .foregroundStyle(supporting)
                        Text(verbatim: WidgetCopy.barValue(bar))
                            .font(.system(.caption, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 4)
                }
            }
        case .accessoryRectangular:
            HStack(spacing: WidgetBudget.rectangularGap) {
                StackedBars(fractions: entry.bars.map(\.fraction))
                    .frame(width: WidgetBudget.rectangularStack, height: WidgetBudget.rectangularStack)
                VStack(alignment: .leading, spacing: 1) {
                    barTitle
                    ForEach(entry.bars.prefix(2)) { bar in
                        barNameRow(bar, dimValue: false)
                            .font(.caption2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 16) {
                StackedBars(fractions: entry.bars.map(\.fraction))
                    .frame(width: 72, height: 72)
                ViewThatFits(in: .vertical) {
                    mediumBarsList(spacing: 4, font: .caption)
                    mediumBarsList(spacing: 2, font: .caption2)
                }
            }
        default:
            ViewThatFits(in: .vertical) {
                smallBars(spacing: 7, track: 7)
                smallBars(spacing: 3, track: 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var inlineBars: some View {
        FittingLine(lines: WidgetCopy.inlineBarLines(
            bars: entry.bars,
            staleDate: entry.stale ? entry.dataDate : nil,
            now: Date()
        ))
    }

    private var barTitle: some View {
        HStack(spacing: 4) {
            Text(entry.deviceName ?? "Cairn")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .widgetAccentable()
                .lineLimit(1)
                .truncationMode(.middle)
            if entry.stale {
                Text(verbatim: WidgetAge.phrase(from: entry.dataDate, to: Date()))
                    .font(.caption2)
                    .foregroundStyle(supporting)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
    }

    private func mediumBarsList(spacing: CGFloat, font: Font) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            barTitle
            ForEach(entry.bars) { bar in
                HStack(spacing: 0) {
                    Text(barLabel(bar))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(verbatim: WidgetCopy.barValue(bar))
                        .monospacedDigit()
                        .foregroundStyle(bar.isEmptyTrack ? supporting : AnyShapeStyle(.primary))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                }
                .font(font)
            }
        }
    }

    private func smallBars(spacing: CGFloat, track: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            barTitle
            VStack(alignment: .leading, spacing: max(2, spacing - 1)) {
                ForEach(entry.bars) { bar in
                    VStack(alignment: .leading, spacing: 3) {
                        barNameRow(bar, dimValue: bar.isEmptyTrack)
                            .font(.caption2)
                        StackedBars(
                            fractions: [bar.isEmptyTrack ? 0 : bar.fraction],
                            fillsHeight: true
                        )
                        .frame(height: track)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private var barNames: [(title: String, providerName: String)] {
        entry.bars.map { (title: $0.title, providerName: $0.providerName) }
    }

    private func barNameRow(_ bar: WidgetBar, dimValue: Bool) -> some View {
        FittingBarRow(
            names: WidgetCopy.barNames(title: bar.title, providerName: bar.providerName, among: barNames),
            value: WidgetCopy.barValue(bar),
            valueStyle: dimValue ? supporting : AnyShapeStyle(.primary)
        )
    }

    private func circularLabels(_ bar: WidgetBar) -> [WidgetLabel] {
        WidgetCopy.circularBarLabels(
            title: bar.title, providerName: bar.providerName, among: barNames,
            staleDate: entry.stale ? entry.dataDate : nil, now: Date()
        )
    }

    private var primaryBar: WidgetBar? {
        entry.bars.first { $0.isEmptyTrack || $0.fraction <= WidgetCopy.urgentFraction } ?? entry.bars.first
    }

    private func barLabel(_ bar: WidgetBar) -> String {
        if bar.title.localizedCaseInsensitiveContains(bar.providerName) {
            return bar.title
        }
        return "\(bar.providerName) · \(bar.title)"
    }
}
