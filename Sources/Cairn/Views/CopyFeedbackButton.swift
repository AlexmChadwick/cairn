import SwiftUI

struct CopyFeedbackButton: View {
    let accessibilityLabel: String
    var isRevealed = true
    @Binding var copied: Bool
    let action: () -> Bool

    @State private var resetTask: Task<Void, Never>?
    @FocusState private var isFocused: Bool
    @Environment(\.reduceAnimations) private var reduceAnimations

    var body: some View {
        Button {
            guard action() else { return }

            withAnimation(Motion.spring) { copied = true }
            AccessibilityNotification.Announcement("Copied").post()
            resetTask?.cancel()
            resetTask = Task {
                try? await Task.sleep(for: .seconds(1.4))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) { copied = false }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(copied ? Theme.positive : AnyShapeStyle(.secondary))
                .symbolEffect(.bounce, value: reduceAnimations ? false : copied)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .padding(-6)
        .opacity(isRevealed || copied || isFocused ? 1 : 0)
        .allowsHitTesting(isRevealed || copied || isFocused)
        .animation(.easeOut(duration: 0.12), value: isRevealed)
        .accessibilityLabel(accessibilityLabel)
        .onDisappear {
            resetTask?.cancel()
            resetTask = nil
        }
    }
}
