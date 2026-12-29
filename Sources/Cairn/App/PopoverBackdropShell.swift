import AppKit
import SwiftUI

/// The AppKit shell that paints the popover's system backdrop as the panel's content view: Liquid
/// Glass from macOS 27, and before it the behind-window menu material. Glass arrives with the macOS
/// 27 cut the panel's bars already make for the system scroll edge effects (`panelBars`), which are
/// what hide scrolled content under a bar on glass; before it the bars use this same material.
///
/// The dashboard goes inside the shell, never beside it. Apple's Liquid Glass guidance is to hand
/// content to the glass view's `contentView` so AppKit can keep it legible, and not to lay glass
/// behind content as a sibling.
@MainActor
enum PopoverBackdropShell {
    /// A fresh shell for `backdrop`, sized to `bounds`: a plain view for the solid panel.
    static func make(_ backdrop: PopoverBackdrop, filling bounds: NSRect) -> NSView {
        guard backdrop == .system else { return NSView(frame: bounds) }
        // An owned container, laid out by autoresizing like the plain content view, keeps the shell
        // out of the business of sizing the dashboard's hosting view.
        let container = HostContainer(frame: bounds)
        container.autoresizingMask = [.width, .height]
        if #available(macOS 27.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = MenuBarPanel.cornerRadius
            glass.contentView = container
            return glass
        }
        let material = menuMaterial(frame: bounds, roundedEdges: [.top, .bottom])
        material.addSubview(container)
        return material
    }

    /// The backdrop a content view paints.
    static func backdrop(of view: NSView) -> PopoverBackdrop {
        if view is NSVisualEffectView { return .system }
        if #available(macOS 27.0, *), view is NSGlassEffectView { return .system }
        return .solid
    }

    /// The view inside a shell that the dashboard's hosting view belongs in.
    static func hostParent(of shell: NSView) -> NSView {
        if #available(macOS 27.0, *), let glass = shell as? NSGlassEffectView, let content = glass.contentView {
            return content
        }
        return shell.subviews.first { $0 is HostContainer } ?? shell
    }

    /// The view a system shell hosts the dashboard in, told apart from any view AppKit adds itself.
    final class HostContainer: NSView {}

    /// The behind-window menu material, always active as a menu extra's is, with the panel's corners
    /// on `roundedEdges`. The mask image is what shapes a behind-window blur: the frame view's layer
    /// mask clips the panel's drawing, but the blur is composited outside the window's layers.
    static func menuMaterial(frame: NSRect, roundedEdges: Set<VerticalEdge>) -> NSVisualEffectView {
        let material = NSVisualEffectView(frame: frame)
        material.autoresizingMask = [.width, .height]
        configureMenuMaterial(material, roundedEdges: roundedEdges)
        return material
    }

    static func configureMenuMaterial(_ material: NSVisualEffectView, roundedEdges: Set<VerticalEdge>) {
        material.material = .menu
        material.blendingMode = .behindWindow
        material.state = .active
        material.maskImage = cornerMask(radius: MenuBarPanel.cornerRadius, roundedEdges: roundedEdges)
    }

    /// A stretchable mask with rounded corners on `roundedEdges` and square corners elsewhere.
    static func cornerMask(radius: CGFloat, roundedEdges: Set<VerticalEdge>) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            // Each shape fills on its own: appended into one path, a rectangle wound against the
            // rounded rectangle would cancel it out under the nonzero rule and punch a hole.
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            if !roundedEdges.contains(.top) {
                NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2).fill()
            }
            if !roundedEdges.contains(.bottom) {
                NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height / 2).fill()
            }
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
