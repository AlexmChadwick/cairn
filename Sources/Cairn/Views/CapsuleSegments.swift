import SwiftUI

/// A row of choices on a capsule track, with a white thumb that slides to the chosen one.
struct CapsuleSegments<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var height: CGFloat = 28
    var fontSize: CGFloat = 13
    var segmentWidth: CGFloat?
    /// The group's name for VoiceOver.
    var accessibilityLabel = "View"

    @Environment(\.popoverBackdrop) private var backdrop
    @Environment(\.reduceAnimations) private var reduceAnimations
    @Namespace private var thumb
    @FocusState private var focused: Value?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { segment($0.value, label: $0.label) }
        }
        .padding(2)
        .frame(height: height)
        .background(Theme.controlFill, in: Capsule())
        .animation(reduceAnimations ? nil : Motion.navigation, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }

    /// The option `delta` places from `value`, or nil past either end.
    static func neighbor(of value: Value, in values: [Value], by delta: Int) -> Value? {
        guard let index = values.firstIndex(of: value), values.indices.contains(index + delta) else { return nil }
        return values[index + delta]
    }

    private func move(from value: Value, by delta: Int) -> KeyPress.Result {
        guard let next = Self.neighbor(of: value, in: options.map(\.value), by: delta) else { return .ignored }
        selection = next
        focused = next
        return .handled
    }

    private func segment(_ value: Value, label: String) -> some View {
        let isSelected = selection == value
        return Button {
            selection = value
        } label: {
            Text(label)
                .font(.system(size: fontSize, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: segmentWidth)
                .frame(maxWidth: segmentWidth == nil ? .infinity : nil, maxHeight: .infinity)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Theme.segmentThumb(over: backdrop))
                            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                            .overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5) }
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focused($focused, equals: value)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onKeyPress(.leftArrow) { move(from: value, by: -1) }
        .onKeyPress(.rightArrow) { move(from: value, by: 1) }
    }
}
