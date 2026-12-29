import SwiftUI

struct PriorityList: View {
    var board: PhoneBoard
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var scaledRingSide: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var scaledNoticeMarkSide: CGFloat = 28

    private var ringSide: CGFloat { MarkSizing.limit(scaledRingSide, to: MarkSizing.ringCap) }
    private var noticeMarkSide: CGFloat { MarkSizing.limit(scaledNoticeMarkSide, to: MarkSizing.noticeCap) }

    var body: some View {
        if !board.pinned.isEmpty {
            section("Pinned", rows: board.pinned)
        }
        if board.showsClear || !board.runningOut.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Running Out")
                if board.runningOut.isEmpty { clearRow }
                ForEach(board.runningOut) { row in
                    limitRow(row)
                }
            }
        }
        if !board.useItOrLoseIt.isEmpty {
            section("Use It or Lose It", rows: board.useItOrLoseIt)
        }
        if !board.notices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Needs Attention")
                ForEach(board.notices) { notice in
                    noticeRow(notice)
                }
            }
        }
        if !board.waiting.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(board.waiting) { notice in
                    waitingRow(notice)
                }
            }
        }
        if !board.usedUp.isEmpty {
            section("Used Up", rows: board.usedUp)
        }
        if board.pinned.isEmpty, board.runningOut.isEmpty, board.usedUp.isEmpty,
           board.useItOrLoseIt.isEmpty, board.notices.isEmpty, board.waiting.isEmpty, !board.hasReportedLimits {
            Text("None of your accounts report a limit yet.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CairnStyle.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ title: String, rows: [PhoneRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title)
            ForEach(rows) { row in
                limitRow(row)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(CairnStyle.caption)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func limitRow(_ row: PhoneRow) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ring(row)
                titles(row)
                Spacer(minLength: 8)
                trailing(row)
                    .layoutPriority(1)
            }
            HStack(alignment: .top, spacing: 12) {
                ring(row)
                VStack(alignment: .leading, spacing: 4) {
                    titles(row)
                    trailing(row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibility)
    }

    private func ring(_ row: PhoneRow) -> some View {
        PriorityRing(
            kind: row.providerKind,
            fraction: row.track.fraction,
            severity: row.severity,
            paceMark: row.paceMark,
            side: ringSide
        )
        .frame(width: ringSide, height: ringSide)
        .fixedSize()
    }

    private func titles(_ row: PhoneRow) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(row.title)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Text(accountLine(row))
                .font(.caption)
                .foregroundStyle(CairnStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
                .truncationMode(row.accountLabel?.contains("@") == true ? .middle : .tail)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func trailing(_ row: PhoneRow) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                trailingAmount(row)
                trailingReset(row)
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .trailing, spacing: 1) {
                trailingAmount(row)
                trailingReset(row)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    @ViewBuilder
    private func trailingAmount(_ row: PhoneRow) -> some View {
        if row.track.isEmptyTrack {
            Text("Used Up")
                .font(.caption.weight(.medium))
                .foregroundStyle(CairnStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(row.amount)
                .font(.body.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(row.severity == .normal ? AnyShapeStyle(.primary) : AnyShapeStyle(row.severity.color(dark: scheme == .dark)))
                .contentTransition(.numericText())
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func trailingReset(_ row: PhoneRow) -> some View {
        if row.track.isEmptyTrack {
            if let reset = row.reset {
                Text(reset)
                    .font(.caption)
                    .foregroundStyle(CairnStyle.caption)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if let callout = row.callout {
            Text(callout)
                .font(.caption.weight(.medium))
                .foregroundStyle(row.severity == .normal ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(row.severity.color(dark: scheme == .dark)))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        } else if let reset = row.reset {
            Text(reset)
                .font(.caption)
                .foregroundStyle(CairnStyle.caption)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func accountLine(_ row: PhoneRow) -> String {
        [row.providerName, row.accountLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func noticeTitle(_ notice: PhoneNotice) -> String {
        [notice.providerName, notice.accountLabel?.nilIfBlank].compactMap { $0 }.joined(separator: " · ")
    }

    private var clearRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(SeverityPalette.positive(dark: scheme == .dark).color)
                .frame(width: ringSide, height: ringSide)
                .background(SeverityPalette.positive(dark: scheme == .dark).color.opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("All Clear")
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Nothing is running out.")
                    .font(.caption)
                    .foregroundStyle(CairnStyle.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func noticeRow(_ notice: PhoneNotice) -> some View {
        HStack(spacing: 12) {
            ProviderMark(kind: notice.providerKind, side: noticeMarkSide)
            VStack(alignment: .leading, spacing: 1) {
                Text(noticeTitle(notice))
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .truncationMode(notice.accountLabel?.contains("@") == true ? .middle : .tail)
                Text(notice.message)
                    .font(.caption)
                    .foregroundStyle(CairnStyle.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(SeverityPalette.warning(dark: scheme == .dark).color)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func waitingRow(_ notice: PhoneNotice) -> some View {
        HStack(spacing: 12) {
            ProviderMark(kind: notice.providerKind, side: ringSide)
            VStack(alignment: .leading, spacing: 2) {
                Text(noticeTitle(notice))
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .truncationMode(notice.accountLabel?.contains("@") == true ? .middle : .tail)
                Text(notice.message)
                    .font(.caption)
                    .foregroundStyle(CairnStyle.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Priority List") {
    let now = Date()
    let result = SampleUsage.fetchResult(now: now, timeZone: .current)
    let board = PhoneModels.board(result.devices[0].snapshot, now: now)
    return ScrollView {
        PriorityList(board: board)
            .padding()
    }
}
#endif
