import SwiftUI

struct AllUsageList: View {
    var cards: [UsageCard]
    var session: UsageSession
    var deviceID: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var scaledMarkSide: CGFloat = 34

    private var markSide: CGFloat { MarkSizing.limit(scaledMarkSide, to: MarkSizing.cardCap) }

    var body: some View {
        if cards.isEmpty {
            Text("This Mac hasn’t published any accounts yet.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CairnStyle.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(cards) { card in
            providerCard(card)
        }
    }

    private func providerCard(_ card: UsageCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                session.noteDevice(deviceID)
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                    session.toggleExpanded(card.id)
                }
            } label: {
                cardHeader(card)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(AccountSpeech.label(provider: card.providerName, account: card.accountLabel, plan: card.plan))
            .accessibilityValue(card.weekly?.accessibility ?? (card.isWaiting ? "Waiting for Usage" : "No weekly allowance"))
            .accessibilityHint(session.isExpanded(card.id) ? "Collapses meters" : "Shows meters")

            if session.isExpanded(card.id) {
                if card.isWaiting {
                    Text("Waiting for the first reading from this Mac.")
                        .font(.caption)
                        .foregroundStyle(CairnStyle.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let problem = card.problem {
                    Label {
                        Text(problem)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(SeverityPalette.warning(dark: scheme == .dark).color)
                            .accessibilityHidden(true)
                    }
                    .font(.caption)
                    .accessibilityElement(children: .combine)
                }
                ForEach(card.meters) { meter in
                    meterRow(meter)
                }
                ForEach(card.figures) { figure in
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(figure.title)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(figure.text)
                                .font(.subheadline)
                                .foregroundStyle(CairnStyle.caption)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(figure.title)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(figure.text)
                                .font(.subheadline)
                                .foregroundStyle(CairnStyle.caption)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func cardHeader(_ card: UsageCard) -> some View {
        ViewThatFits(in: .horizontal) {
            headerLine(card, stacked: false)
            headerLine(card, stacked: true)
        }
    }

    private func headerLine(_ card: UsageCard, stacked: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ProviderMark(kind: card.providerKind, side: markSide)
            if stacked {
                VStack(alignment: .leading, spacing: 4) {
                    AccountTitle(name: card.providerName, label: card.accountLabel, plan: card.plan)
                    if let weekly = card.weekly {
                        WeeklyTrailer(headline: weekly)
                    }
                }
                Spacer(minLength: 8)
            } else {
                AccountTitle(name: card.providerName, label: card.accountLabel, plan: card.plan)
                Spacer(minLength: 8)
                if let weekly = card.weekly {
                    WeeklyTrailer(headline: weekly)
                }
            }
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(session.isExpanded(card.id) ? 0 : -90))
                .accessibilityHidden(true)
        }
    }

    private func meterRow(_ meter: UsageMeter) -> some View {
        ViewThatFits(in: .horizontal) {
            meterLine(meter, stacked: false)
            meterLine(meter, stacked: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meter.accessibility)
    }

    private func meterLine(_ meter: UsageMeter, stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if stacked {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meter.title)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    meterFacts(meter, alignment: .leading)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(meter.title)
                        .font(.subheadline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    meterFacts(meter, alignment: .trailing)
                }
            }
            MeterTrack(fraction: meter.fraction, severity: meter.severity, paceMark: meter.paceMark)
        }
    }

    private func meterFacts(_ meter: UsageMeter, alignment: HorizontalAlignment) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                meterAmount(meter)
                meterReset(meter)
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: alignment, spacing: 1) {
                meterAmount(meter)
                meterReset(meter)
            }
            .fixedSize(horizontal: true, vertical: true)
        }
    }

    private func meterAmount(_ meter: UsageMeter) -> some View {
        let tone = meter.severity == .normal
            ? AnyShapeStyle(CairnStyle.caption)
            : AnyShapeStyle(meter.severity.color(dark: scheme == .dark))
        return Text(meter.amount)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(tone)
            .monospacedDigit()
            .contentTransition(.numericText())
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func meterReset(_ meter: UsageMeter) -> some View {
        if let reset = meter.reset {
            Text(reset)
                .font(.caption)
                .foregroundStyle(CairnStyle.caption)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#if DEBUG
#Preview("All Usage List") {
    let now = Date()
    let result = SampleUsage.fetchResult(now: now, timeZone: .current)
    let cards = PhoneModels.cards(result.devices[0].snapshot, now: now)
    return ScrollView {
        AllUsageList(cards: cards, session: UsageSession(), deviceID: result.devices[0].id)
            .padding()
    }
}
#endif
