import AppKit
import SwiftUI

/// A page of the panel, which scrolls under the bars `panelBars` sets above and below it.
struct PopoverScrollView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical) {
            content
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
    }
}

extension View {
    /// Sets `top` and `bottom` over a scrolling page of the panel. Content scrolls cleanly under the
    /// top bar, which hides it. Content under the bottom bar blurs behind it: from macOS 27 with the
    /// system's soft scroll edge effect, before it with frosted glass. Nothing is drawn behind the bottom
    /// bar while nothing is under it.
    ///
    /// Over the system backdrop the bars never paint the solid panel's color. From macOS 27, where the
    /// shell is Liquid Glass, the top bar hides content with the system's hard scroll edge effect, made
    /// for glass. Before it, both bars hide content behind the shell's own behind-window material, so
    /// they read as one surface with it, not a second layer of material.
    func panelBars(@ViewBuilder top: () -> some View, @ViewBuilder bottom: () -> some View) -> some View {
        modifier(PanelBars(top: top(), bottom: bottom()))
    }
}

private struct PanelBars<Top: View, Bottom: View>: ViewModifier {
    /// How far content must be under the bottom bar to frost it fully.
    private static var fullFrost: CGFloat { 12 }

    let top: Top
    let bottom: Bottom
    @Environment(\.popoverBackdrop) private var backdrop
    @State private var underBottom: CGFloat = 0

    func body(content: Content) -> some View {
        let barred = topBar(over: content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let below = geometry.contentSize.height + geometry.contentInsets.bottom
                    - geometry.containerSize.height - geometry.contentOffset.y
                return min(max(below / Self.fullFrost, 0), 1)
            } action: { _, under in
                underBottom = under
            })
        if #available(macOS 27, *) {
            barred
                .safeAreaBar(edge: .bottom, spacing: 0) { bottom }
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .scrollEdgeEffectHidden(underBottom == 0, for: .bottom)
        } else {
            barred.safeAreaInset(edge: .bottom, spacing: 0) {
                bottom.background {
                    if backdrop == .solid {
                        FooterFrost(opacity: underBottom)
                            .padding(.top, -FooterFrost.reach)
                    } else {
                        ShellMaterial(edge: .bottom, opacity: underBottom)
                    }
                }
            }
        }
    }

    /// The top bar's structure depends only on the OS, never on the backdrop, so switching Background
    /// repaints the bar without rebuilding the page under it or losing its scroll position.
    /// Its macOS 27 cut matches the shell's (`PopoverBackdropShell`): the edge effect is for glass.
    @ViewBuilder
    private func topBar(over content: some View) -> some View {
        if #available(macOS 27, *) {
            content
                .safeAreaBar(edge: .top, spacing: 0) {
                    top.background { if backdrop == .solid { Theme.panelBody } }
                }
                .scrollEdgeEffectStyle(.hard, for: .top)
                .scrollEdgeEffectHidden(backdrop == .solid, for: .top)
        } else {
            content.safeAreaInset(edge: .top, spacing: 0) {
                top.background {
                    if backdrop == .solid { Theme.panelBody } else { ShellMaterial(edge: .top, opacity: 1) }
                }
            }
        }
    }
}

/// The shell's own behind-window menu material behind a bar on the system backdrop before macOS 27,
/// with the panel's corners on the edge the bar shares with the panel. It samples the desktop exactly
/// as the shell does, so the bar hides the page without a seam or a second tint.
private struct ShellMaterial: NSViewRepresentable {
    let edge: VerticalEdge
    let opacity: CGFloat

    func makeNSView(context: Context) -> MaterialView {
        let material = MaterialView()
        PopoverBackdropShell.configureMenuMaterial(material, roundedEdges: [edge])
        return material
    }

    func updateNSView(_ view: MaterialView, context: Context) {
        view.alphaValue = opacity
    }

    /// Clicks on an empty stretch of the bar go to the panel, as they do over the solid bar's color.
    final class MaterialView: NSVisualEffectView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// The frosted glass behind the bottom bar before macOS 27: an in-window blur of what is under it, in
/// the material whose tint comes closest to the panel's, washed halfway back to the panel's color so the
/// tint barely shows. It is full from the panel's edge to just short of the bar's top and fades out a
/// little above it.
private struct FooterFrost: NSViewRepresentable {
    /// How far the frost reaches above the bar into the page.
    static let reach: CGFloat = 10

    let opacity: CGFloat

    func makeNSView(context: Context) -> FrostView { FrostView() }

    func updateNSView(_ view: FrostView, context: Context) {
        view.alphaValue = opacity
    }

    final class FrostView: NSView {
        private let blur = NSVisualEffectView()
        private let wash = CALayer()
        private let fade = CAGradientLayer()

        init() {
            super.init(frame: .zero)
            blur.material = .menu
            blur.blendingMode = .withinWindow
            blur.state = .active
            addSubview(blur)
            wantsLayer = true
            wash.zPosition = 1
            layer?.addSublayer(wash)
            fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fade.startPoint = CGPoint(x: 0.5, y: 0)
            fade.endPoint = CGPoint(x: 0.5, y: 1)
            layer?.mask = fade
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            blur.frame = bounds
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fade.frame = bounds
            wash.frame = bounds
            effectiveAppearance.performAsCurrentDrawingAppearance {
                wash.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.5).cgColor
            }
            let fadeLength = FooterFrost.reach + 4
            fade.locations = [0, NSNumber(value: Double(max(bounds.height - fadeLength, 0) / max(bounds.height, 1))), 1]
            CATransaction.commit()
        }
    }
}
