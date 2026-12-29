import AppKit
import SwiftUI

/// A titled group of rows in a card, the way the sign-in sheets group theirs.
struct OpenUsageImportGroup<Content: View>: View {
    let title: String
    var symbol: String?
    var tint: Color = .secondary
    var caption: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .importScrollStop()
            }
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardFill, in: .rect(cornerRadius: Theme.cardCornerRadius))
        }
    }
}

/// One line in a group: an optional provider mark, a title, and a trailing note or a reason below.
struct OpenUsageImportRow: View {
    var icon: String?
    let title: String
    /// Short, on the title's line.
    var trailing: String?
    /// A sentence or two, under the title.
    var detail: String?
    /// What VoiceOver says for the mark, such as the provider's name.
    var iconLabel: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let icon {
                ProviderIcon(id: icon, side: 16, inset: 0.06)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + (NSFont.preferredFont(forTextStyle: .subheadline).capHeight / 2) }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // Both wrap instead of truncating, so a long account name or note stays whole;
                    // they share the first line's baseline.
                    Text(title)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if let trailing {
                        Spacer(minLength: 0)
                        Text(trailing)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                    }
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .importScrollStop()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([iconLabel, title, trailing, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A scroll view exactly as tall as what it holds, up to `maxHeight`, so a sheet or the prompt panel
/// sizes to its content instead of to whatever height it is offered. The default cap leaves the
/// screen room for the header, the buttons, and the panel's inset, so a typical import shows whole.
/// When the content is taller, the scroll bar shows, a divider marks the bottom edge, and the visible
/// area ends between two rows (`importScrollStop`), never partway through one.
struct OpenUsageImportScroll<Content: View>: View {
    var maxHeight: CGFloat?
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0
    @State private var stops = OpenUsageImportScrollStops()
    /// The visible height of the screen the window is on; nil until the view has a window.
    @State private var windowScreenHeight: CGFloat?

    /// What the header, the buttons, and the panel's inset above and below take from the screen.
    private static var reservedHeight: CGFloat { 190 }
    /// Half the gap between two rows, where an overflowing list ends.
    private static var gap: CGFloat { 5 }

    /// The tallest the list may be on a screen with `visibleHeight` to give. The reserve is always kept, so
    /// on a small screen the list is shorter than it would like to be rather than pushing the header or the
    /// buttons off the screen.
    static func cap(visibleHeight: CGFloat) -> CGFloat {
        max(visibleHeight - reservedHeight, 0)
    }

    /// The cap on the main screen, for a view that has no window yet.
    static var screenCap: CGFloat {
        Self.cap(visibleHeight: NSScreen.main?.visibleFrame.height ?? 800)
    }

    private var cap: CGFloat { maxHeight ?? windowScreenHeight.map { Self.cap(visibleHeight: $0) } ?? Self.screenCap }
    private var overflows: Bool { contentHeight > cap }

    private var visibleHeight: CGFloat {
        guard overflows else { return max(contentHeight, 1) }
        let lastWhole = stops.bottoms.values.filter { $0 + Self.gap <= cap }.max()
        return lastWhole.map { $0 + Self.gap } ?? cap
    }

    var body: some View {
        ScrollView {
            content
                .coordinateSpace(.named(OpenUsageImportScrollStops.space))
                .environment(stops)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(overflows ? .visible : .never)
        .scrollIndicatorsFlash(trigger: overflows)
        .frame(height: visibleHeight)
        .overlay(alignment: .bottom) {
            if overflows { Divider() }
        }
        .background(WindowScreenReader { windowScreenHeight = $0 })
    }
}

/// Where each row of an `OpenUsageImportScroll` ends, in the scroll's content, so an overflowing
/// list can end between rows.
@MainActor
@Observable
final class OpenUsageImportScrollStops {
    nonisolated static let space = "OpenUsageImportScroll"
    private(set) var bottoms: [UUID: CGFloat] = [:]

    func set(_ id: UUID, _ bottom: CGFloat?) {
        guard bottoms[id] != bottom else { return }
        bottoms[id] = bottom
    }
}

/// Reports where this row ends to the enclosing `OpenUsageImportScroll`, if there is one.
private struct OpenUsageImportScrollStop: ViewModifier {
    @Environment(OpenUsageImportScrollStops.self) private var stops: OpenUsageImportScrollStops?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(OpenUsageImportScrollStops.space)).maxY }) { stops?.set(id, $0) }
            .onDisappear { stops?.set(id, nil) }
    }
}

extension View {
    /// Marks a place an overflowing `OpenUsageImportScroll` may end: just below this view.
    func importScrollStop() -> some View {
        modifier(OpenUsageImportScrollStop())
    }
}

/// The sheet's one full-width button, for a step with nothing to cancel.
struct OpenUsageImportDoneButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .padding([.horizontal, .top], 20)
        .padding(.bottom, 20)
    }
}

/// Reports the visible height of the screen the view's window is on, again when the window is attached,
/// when it moves to another screen (including one with the same scale), and after a layout pass. The
/// main screen stands in for a window that has no screen yet.
private struct WindowScreenReader: NSViewRepresentable {
    var onChange: @MainActor (CGFloat?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ReaderView)?.onChange = onChange
    }

    final class ReaderView: NSView {
        var onChange: (@MainActor (CGFloat?) -> Void)?
        private var reported: CGFloat?

        /// Stops listening to the window the view is leaving.
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let window {
                NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: window)
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(windowDidChangeScreen(_:)),
                    name: NSWindow.didChangeScreenNotification, object: window
                )
            }
            report()
        }

        @objc private func windowDidChangeScreen(_ notification: Notification) {
            report()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            report()
        }

        override func layout() {
            super.layout()
            report()
        }

        /// Reports only a change, so a layout pass that finds the same screen does nothing.
        private func report() {
            guard window != nil, let height = (window?.screen ?? NSScreen.main)?.visibleFrame.height,
                  height != reported else { return }
            reported = height
            Task { @MainActor [weak self] in self?.onChange?(height) }
        }
    }
}
