import AppKit
import Observation
import SwiftUI

/// Which backdrop the popover is presenting on.
enum PopoverBackdrop: String, Equatable, Sendable {
    /// The system menu-extra look: Liquid Glass from macOS 27, the translucent menu material before it.
    case system
    /// The plain opaque panel, in the window background color.
    case solid
}

/// The Background setting, on Settings > Appearance > Background: System gives the popover the
/// translucent look of the system menu extras (Control Center's Wi-Fi and Weather); Solid keeps the
/// opaque panel. Solid is also what the Mac's own accessibility display settings fall back to.
enum PopoverBackgroundStyle: String, Hashable, Sendable, CaseIterable {
    case system
    case solid

    static let key = "popoverBackground"

    static func current(in defaults: UserDefaults = .standard) -> PopoverBackgroundStyle {
        defaults.enumValue(forKey: key, default: .system)
    }

    var label: String {
        switch self {
        case .system: return "System"
        case .solid: return "Solid"
        }
    }

    /// What the panel shows for this pick: System stays translucent unless the Mac is reducing
    /// transparency or increasing contrast, which both ask for an opaque backing.
    func resolved(for display: DisplayAccessibility) -> PopoverBackdrop {
        self == .system && !display.prefersOpaqueBackgrounds ? .system : .solid
    }
}

/// The two accessibility display settings that decide whether translucency is welcome.
struct DisplayAccessibility: Equatable, Sendable {
    var reducesTransparency = false
    var increasesContrast = false

    var prefersOpaqueBackgrounds: Bool { reducesTransparency || increasesContrast }

    /// The settings that are on, named as System Settings > Accessibility > Display names them.
    var opaqueSettingNames: String? {
        switch (reducesTransparency, increasesContrast) {
        case (true, true): return "Reduce Transparency and Increase Contrast"
        case (true, false): return "Reduce Transparency"
        case (false, true): return "Increase Contrast"
        case (false, false): return nil
        }
    }

    @MainActor static var current: DisplayAccessibility {
        let workspace = NSWorkspace.shared
        return DisplayAccessibility(
            reducesTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            increasesContrast: workspace.accessibilityDisplayShouldIncreaseContrast
        )
    }
}

/// Owns the resolved Background, so the panel's shell and the SwiftUI pages read one backdrop
/// instead of each opening the defaults and the accessibility settings.
///
/// Settings writes the pick straight to the defaults (`@AppStorage`). Once `observeChanges()` runs,
/// the store follows that write and the system's accessibility display notification, so the panel
/// changes the moment either does. The accessibility reading is injected so tests never depend on
/// the host Mac's settings.
@MainActor
@Observable
final class PopoverBackgroundStore {
    /// The user's pick.
    private(set) var style: PopoverBackgroundStyle
    /// The backdrop the panel shows: the pick, once the accessibility settings are applied.
    private(set) var backdrop: PopoverBackdrop
    /// The accessibility display settings the backdrop was last resolved against.
    private(set) var accessibility: DisplayAccessibility

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let display: @MainActor () -> DisplayAccessibility
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(
        defaults: UserDefaults = .standard,
        display: @escaping @MainActor () -> DisplayAccessibility = { .current }
    ) {
        let style = PopoverBackgroundStyle.current(in: defaults)
        self.defaults = defaults
        self.display = display
        let accessibility = display()
        self.style = style
        self.accessibility = accessibility
        backdrop = style.resolved(for: accessibility)
    }

    /// The caption under Settings > Appearance > Background while the Mac's accessibility settings
    /// hold a System pick on Solid, so the pick doesn't look ignored.
    var fallbackNote: String? {
        guard style == .system, backdrop == .solid, let names = accessibility.opaqueSettingNames else { return nil }
        let verb = accessibility.reducesTransparency && accessibility.increasesContrast ? "are" : "is"
        return "Shows Solid while \(names) \(verb) on."
    }

    /// Persists a pick and applies it.
    func select(_ style: PopoverBackgroundStyle) {
        defaults.set(style.rawValue, forKey: PopoverBackgroundStyle.key)
        refresh()
    }

    /// Re-reads the pick and the accessibility settings. Assigns only what changed, so observers
    /// (the panel's shell, the pages) never redo work for an unrelated defaults write.
    func refresh() {
        let style = PopoverBackgroundStyle.current(in: defaults)
        let accessibility = display()
        let backdrop = style.resolved(for: accessibility)
        if style != self.style { self.style = style }
        if accessibility != self.accessibility { self.accessibility = accessibility }
        guard backdrop != self.backdrop else { return }
        self.backdrop = backdrop
        AppLog.info(.statusItem, "Popover background is now \(backdrop.rawValue) (picked \(style.rawValue))")
    }

    /// Follows the Settings pick and the Mac's accessibility display settings for the app's lifetime.
    func observeChanges() {
        guard observers.isEmpty else { return }
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil,
                queue: .main,
                using: refresh
            ),
            NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: defaults,
                queue: .main,
                using: refresh
            ),
        ]
    }
}

extension EnvironmentValues {
    /// The popover's resolved backdrop. Views hosted outside the popover (alone, in tests) present
    /// against the solid panel.
    @Entry var popoverBackdrop: PopoverBackdrop = .solid

    /// Increase Contrast from System Settings. Off by default, so a view drawn outside the popover
    /// keeps the ordinary text colours.
    @Entry var increasesContrast = false
}

/// Hands the store's resolved backdrop to the pages, and follows it as it changes.
struct PopoverBackdropEnvironment: ViewModifier {
    let store: PopoverBackgroundStore

    func body(content: Content) -> some View {
        content
            .environment(\.popoverBackdrop, store.backdrop)
            .environment(\.increasesContrast, store.accessibility.increasesContrast)
    }
}
