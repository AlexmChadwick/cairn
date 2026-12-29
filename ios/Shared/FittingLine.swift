import SwiftUI

/// Shows the first line whose full width fits. `ViewThatFits` is the system tool for this:
/// a child that would truncate is wider than the slot, so the next, shorter line is used.
struct FittingLine: View {
    var lines: [String]
    var symbol: String? = nil

    var body: some View {
        switch lines.count {
        case 0:
            EmptyView()
        case 1:
            line(lines[0])
        case 2:
            ViewThatFits(in: .horizontal) {
                line(lines[0])
                line(lines[1])
            }
        case 3:
            ViewThatFits(in: .horizontal) {
                line(lines[0])
                line(lines[1])
                line(lines[2])
            }
        case 4:
            ViewThatFits(in: .horizontal) {
                line(lines[0])
                line(lines[1])
                line(lines[2])
                line(lines[3])
            }
        default:
            ViewThatFits(in: .horizontal) {
                line(lines[0])
                line(lines[1])
                line(lines[2])
                line(lines[3])
                line(lines[4])
            }
        }
    }

    private func line(_ text: String) -> some View {
        let body: Text
        if let symbol {
            body = Text("\(Text(verbatim: text)) \(Image(systemName: symbol))")
        } else {
            body = Text(verbatim: text)
        }
        return body.lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}

/// Caption labels for the circular platter. A tight label is 9 pt, used only when the
/// provider name does not fit at caption size.
struct FittingWidgetLabels: View {
    var labels: [WidgetLabel]

    var body: some View {
        switch labels.count {
        case 0:
            EmptyView()
        case 1:
            styled(labels[0])
        case 2:
            ViewThatFits(in: .horizontal) {
                styled(labels[0])
                styled(labels[1])
            }
        case 3:
            ViewThatFits(in: .horizontal) {
                styled(labels[0])
                styled(labels[1])
                styled(labels[2])
            }
        default:
            ViewThatFits(in: .horizontal) {
                styled(labels[0])
                styled(labels[1])
                styled(labels[2])
                styled(labels[3])
            }
        }
    }

    private func styled(_ label: WidgetLabel) -> some View {
        Text(verbatim: label.text)
            .font(label.style == .tight ? .system(size: 9, weight: .semibold) : .caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// A name and a trailing value. The value keeps its width, and the name shortens to what is left.
struct FittingBarRow: View {
    var names: [String]
    var value: String
    var valueStyle: AnyShapeStyle = AnyShapeStyle(.primary)

    var body: some View {
        HStack(spacing: 0) {
            nameChoices
            Spacer(minLength: 4)
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(valueStyle)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
    }

    @ViewBuilder
    private var nameChoices: some View {
        switch names.count {
        case 0:
            EmptyView()
        case 1:
            name(names[0])
        case 2:
            ViewThatFits(in: .horizontal) {
                name(names[0])
                name(names[1])
            }
        default:
            ViewThatFits(in: .horizontal) {
                name(names[0])
                name(names[1])
                name(names[2])
            }
        }
    }

    private func name(_ text: String) -> some View {
        Text(verbatim: text).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}
