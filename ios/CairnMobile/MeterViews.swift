import SwiftUI

struct MeterTrack: View {
    var fraction: Double
    var severity: MeterSeverity
    var paceMark: Double?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(CairnTheme.meterTrack)
                if fraction > 0 {
                    Capsule(style: .continuous)
                        .fill(severity.color(dark: scheme == .dark))
                        .frame(width: max(4, (width * min(max(fraction, 0), 1)).rounded()))
                }
                if let paceMark {
                    Capsule(style: .continuous)
                        .fill(CairnTheme.paceMark)
                        .frame(width: 2, height: height + 6)
                        .offset(x: min(max(width * paceMark - 1, 0), max(0, width - 2)))
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct PriorityRing: View {
    var kind: String
    var fraction: Double
    var severity: MeterSeverity
    var paceMark: Double?
    var side: CGFloat = 36
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Circle()
                .stroke(CairnTheme.meterTrack, lineWidth: 3)
            if Self.drawsArc(for: fraction) {
                Circle()
                    .trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(severity.color(dark: scheme == .dark), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if let paceMark {
                PaceTick(mark: paceMark)
                    .stroke(CairnTheme.paceMark, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            ProviderMark(kind: kind, side: Self.markSide(for: side))
        }
        .accessibilityHidden(true)
    }

    /// A round cap draws a dot at 12 o'clock even for an empty trim, so nothing is stroked at zero.
    nonisolated static func drawsArc(for fraction: Double) -> Bool { fraction > 0 }

    /// The glyph keeps half the ring’s diameter so it scales with Dynamic Type.
    nonisolated static func markSide(for ringSide: CGFloat) -> CGFloat {
        (ringSide * 0.5).rounded()
    }
}

/// A short stroke across the ring, clockwise from 12 o’clock by `mark` of a turn.
struct PaceTick: Shape {
    var mark: Double

    func path(in rect: CGRect) -> Path {
        let angle = mark * 2 * .pi
        func point(_ radius: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + radius * sin(angle), y: rect.midY - radius * cos(angle))
        }
        var path = Path()
        path.move(to: point(rect.width / 2 - 5))
        path.addLine(to: point(rect.width / 2 + 1))
        return path
    }
}

struct WeeklyTrailer: View {
    var headline: WeeklyHeadline

    var body: some View {
        Group {
            if headline.track.isEmptyTrack {
                Text("Used Up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CairnStyle.caption)
            } else if let percent = headline.percentText {
                Text(percent)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(CairnStyle.caption)
                    .contentTransition(.numericText())
            }
        }
        .accessibilityLabel(headline.accessibility)
    }
}

struct AccountTitle: View {
    var name: String
    var label: String?
    var plan: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var lineLimit: Int { typeSize.isAccessibilitySize ? 4 : 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: typeSize.isAccessibilitySize ? 4 : 2) {
            Text(name)
                .font(.body.weight(.semibold))
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(CairnStyle.caption)
                    .lineLimit(lineLimit)
                    .fixedSize(horizontal: false, vertical: true)
                    .truncationMode(label?.contains("@") == true ? .middle : .tail)
            }
        }
    }

    private var detail: String? {
        let parts = [label?.nilIfBlank, plan?.nilIfBlank].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
