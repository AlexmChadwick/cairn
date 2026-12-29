import AppKit
import SwiftUI

struct DashboardMetricRow: View {
    @Environment(\.increasesContrast) private var increasesContrast
    @Environment(\.dashboardDensity) private var density

    let model: DashboardRowModel
    var onToggleMeterStyle: (() -> Void)?
    var onToggleResetDisplay: (() -> Void)?
    var paceTooltip: String?
    var valueTooltip: String?
    var resetTooltip: String?
    var figure: (AnyView) -> AnyView = { $0 }

    static let font: Font = .system(size: 12)
    static let resetFont: Font = .system(size: 11)

    var body: some View {
        Group {
            switch model.mark {
            case .bar(let fill, let severity, let value, let reset, let isUsedUp):
                HStack(alignment: .firstTextBaseline, spacing: DashboardGrid.columnGap) {
                    label
                        .frame(width: DashboardGrid.labelWidth, alignment: .leading)
                    LevelIndicator(fill: fill, severity: severity, paceMark: model.paceMark)
                        .frame(height: DashboardGrid.levelHeight)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + NSFont.systemFont(ofSize: 12).capHeight / 2 }
                        .hoverTooltip(paceTooltip)
                    valueText(value, severity: severity)
                        .frame(width: DashboardGrid.valueWidth, alignment: .trailing)
                    resetText(reset, isUsedUp: isUsedUp)
                        .frame(width: model.showsClockTimes ? DashboardGrid.clockResetWidth : DashboardGrid.resetWidth, alignment: .trailing)
                }
                .opacity(model.isFaded ? 0.5 : 1)
                .accessibilityActions {
                    if let onToggleMeterStyle {
                        Button(model.displaysRemaining ? "Show Used" : "Show Left", action: onToggleMeterStyle)
                    }
                    if reset != nil, let onToggleResetDisplay {
                        Button(model.showsClockTimes ? "Show Countdown" : "Show Reset Time", action: onToggleResetDisplay)
                    }
                }
                .accessibilityValue(Self.accessibilityValue(severity: severity, isUsedUp: isUsedUp, pace: paceTooltip))
            case .value(let text, let detail, let severity):
                HStack(alignment: .firstTextBaseline, spacing: DashboardGrid.columnGap) {
                    label
                    Spacer(minLength: 0)
                    figure(AnyView(
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(text)
                                .foregroundStyle(figureStyle(severity))
                            if let detail {
                                Text(" · \(detail)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .monospacedDigit()
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .fixedSize()
                        .accessibilityValue(Self.expiryAccessibilityValue(severity) ?? "")
                    ))
                }
            }
        }
        .font(Self.font)
        .frame(maxWidth: .infinity, minHeight: density.rowHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(model.label)
            .lineLimit(1)
    }

    /// A figure keeps the row's colour until it warns.
    private func figureStyle(_ severity: WidgetData.MeterSeverity) -> AnyShapeStyle {
        severity == .normal ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.severityTextColor(severity, increasesContrast: increasesContrast))
    }

    private func amountStyle(_ severity: WidgetData.MeterSeverity) -> AnyShapeStyle {
        severity == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.severityTextColor(severity, increasesContrast: increasesContrast))
    }

    static func expiryAccessibilityValue(_ severity: WidgetData.MeterSeverity) -> String? {
        switch severity {
        case .normal: nil
        case .warning: "a reset expires within 7 days"
        case .critical: "a reset expires within 48 hours"
        }
    }

    /// A bar's level reads only as colour, so the same severity the Priority board states as a section
    /// ("Running Out", "Used Up") is carried through as the row's value.
    static func levelAccessibilityValue(severity: WidgetData.MeterSeverity, isUsedUp: Bool) -> String {
        if isUsedUp { return "used up" }
        return switch severity {
        case .normal: ""
        case .warning: "running out"
        case .critical: "critically low"
        }
    }

    /// The level, then where an even pace would put the bar, which sighted users get from the tick and its tooltip.
    /// A used-up bar skips the pace, whose text would only repeat that the limit is reached.
    static func accessibilityValue(severity: WidgetData.MeterSeverity, isUsedUp: Bool, pace: String?) -> String {
        let spokenPace = isUsedUp ? nil : pace?.replacingOccurrences(of: "~", with: "about ")
        return [levelAccessibilityValue(severity: severity, isUsedUp: isUsedUp), spokenPace]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder
    private func valueText(_ value: String, severity: WidgetData.MeterSeverity) -> some View {
        let text = Text(value)
            .accessibilityLabel(model.spokenValue ?? value)
            .foregroundStyle(amountStyle(severity))
            .monospacedDigit()
            .lineLimit(1)
            .contentTransition(.numericText())
            .fixedSize()
        if let onToggleMeterStyle {
            Button(action: onToggleMeterStyle) { text }
                .buttonStyle(.plain)
                .hoverTooltip(valueTooltip)
        } else {
            text
        }
    }

    /// Blank when there's no reset, so the row's bar keeps the same length as its neighbours.
    @ViewBuilder
    private func resetText(_ reset: String?, isUsedUp: Bool) -> some View {
        let text = Text(reset ?? "")
            .accessibilityLabel(model.spokenReset ?? reset ?? "")
            .font(Self.resetFont)
            .foregroundStyle(amountStyle(isUsedUp ? .critical : .normal))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        if reset != nil, let onToggleResetDisplay {
            Button(action: onToggleResetDisplay) { text }
                .buttonStyle(.plain)
                .hoverTooltip(resetTooltip)
        } else {
            text
        }
    }
}
