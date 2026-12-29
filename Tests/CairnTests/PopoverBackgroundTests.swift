import AppKit
import SwiftUI
import XCTest
@testable import Cairn

/// The Background setting: its default, its persistence, and the fallback to Solid when the Mac asks
/// for less transparency or more contrast. The accessibility settings are injected throughout, so no
/// test depends on how the host Mac is set up.
@MainActor
final class PopoverBackgroundTests: XCTestCase {
    func testSystemIsTheDefaultAndShowsTheSystemMaterial() {
        let store = PopoverBackgroundStore(defaults: isolatedDefaults(), display: { DisplayAccessibility() })
        XCTAssertEqual(store.style, .system)
        XCTAssertEqual(store.backdrop, .system)
    }

    func testReduceTransparencyAndIncreaseContrastEachFallBackToSolid() {
        let cases: [(PopoverBackgroundStyle, DisplayAccessibility, PopoverBackdrop)] = [
            (.system, DisplayAccessibility(), .system),
            (.system, DisplayAccessibility(reducesTransparency: true), .solid),
            (.system, DisplayAccessibility(increasesContrast: true), .solid),
            (.system, DisplayAccessibility(reducesTransparency: true, increasesContrast: true), .solid),
            (.solid, DisplayAccessibility(), .solid),
            (.solid, DisplayAccessibility(reducesTransparency: true), .solid),
        ]
        for (style, display, expected) in cases {
            XCTAssertEqual(style.resolved(for: display), expected, "\(style) with \(display)")
        }
    }

    func testTheStoreFallsBackToSolidAtLaunchWhenTheMacReducesTransparency() {
        let store = PopoverBackgroundStore(
            defaults: isolatedDefaults(),
            display: { DisplayAccessibility(reducesTransparency: true) }
        )
        XCTAssertEqual(store.style, .system, "the pick is kept, only the backdrop falls back")
        XCTAssertEqual(store.backdrop, .solid)
    }

    func testTheBackdropFollowsTheAccessibilitySettingsBothWays() {
        let display = DisplayBox()
        let store = PopoverBackgroundStore(defaults: isolatedDefaults(), display: { display.value })

        display.value.increasesContrast = true
        store.refresh()
        XCTAssertEqual(store.backdrop, .solid)

        display.value.increasesContrast = false
        store.refresh()
        XCTAssertEqual(store.backdrop, .system, "turning the setting back off restores the material")
    }

    func testThePickPersistsAcrossLaunches() {
        let defaults = isolatedDefaults()
        PopoverBackgroundStore(defaults: defaults, display: { DisplayAccessibility() }).select(.solid)
        XCTAssertEqual(defaults.string(forKey: PopoverBackgroundStyle.key), "solid")

        let relaunched = PopoverBackgroundStore(defaults: defaults, display: { DisplayAccessibility() })
        XCTAssertEqual(relaunched.style, .solid)
        XCTAssertEqual(relaunched.backdrop, .solid)

        relaunched.select(.system)
        XCTAssertEqual(PopoverBackgroundStore(defaults: defaults, display: { DisplayAccessibility() }).backdrop, .system)
    }

    func testAnUnknownStoredValueReadsAsSystem() {
        let defaults = isolatedDefaults()
        defaults.set("frosted", forKey: PopoverBackgroundStyle.key)
        XCTAssertEqual(PopoverBackgroundStyle.current(in: defaults), .system)
    }

    /// Settings writes the pick through `@AppStorage`, straight to the defaults; the store follows it.
    func testTheStoreFollowsAPickWrittenToTheDefaults() async throws {
        let defaults = isolatedDefaults()
        let store = PopoverBackgroundStore(defaults: defaults, display: { DisplayAccessibility() })
        store.observeChanges()

        defaults.set(PopoverBackgroundStyle.solid.rawValue, forKey: PopoverBackgroundStyle.key)
        try await waitUntil { store.backdrop == .solid }
        XCTAssertEqual(store.style, .solid)

        defaults.set(PopoverBackgroundStyle.system.rawValue, forKey: PopoverBackgroundStyle.key)
        try await waitUntil { store.backdrop == .system }
    }

    func testSettingsExplainsWhenTheMacHoldsSystemOnSolid() {
        let display = DisplayBox()
        let defaults = isolatedDefaults()
        let store = PopoverBackgroundStore(defaults: defaults, display: { display.value })
        XCTAssertNil(store.fallbackNote, "System shows as System, with nothing to explain")

        display.value.reducesTransparency = true
        store.refresh()
        XCTAssertEqual(store.fallbackNote, "Shows Solid while Reduce Transparency is on.")

        display.value.increasesContrast = true
        store.refresh()
        XCTAssertEqual(store.fallbackNote, "Shows Solid while Reduce Transparency and Increase Contrast are on.")

        display.value.reducesTransparency = false
        store.refresh()
        XCTAssertEqual(store.fallbackNote, "Shows Solid while Increase Contrast is on.")

        store.select(.solid)
        XCTAssertNil(store.fallbackNote, "a Solid pick needs no note")
    }

    /// The light thumb lets a little of the material through; Solid keeps its opaque white thumb.
    func testTheSegmentThumbSoftensOnlyOverTheMaterialInLightMode() {
        func alpha(_ color: Color, _ name: NSAppearance.Name) -> CGFloat {
            var alpha: CGFloat = 0
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                alpha = NSColor(color).usingColorSpace(.sRGB)!.alphaComponent
            }
            return alpha
        }
        XCTAssertEqual(alpha(Theme.segmentThumb(over: .solid), .aqua), 1)
        XCTAssertEqual(alpha(Theme.segmentThumb(over: .system), .aqua), 0.9, accuracy: 0.001)
        XCTAssertEqual(alpha(Theme.segmentThumb(over: .system), .darkAqua), alpha(Theme.segmentThumb(over: .solid), .darkAqua))
    }

    func testTheLabelsAreTitleCase() {
        XCTAssertEqual(PopoverBackgroundStyle.allCases.map(\.label), ["System", "Solid"])
    }

    /// Increase Contrast darkens the custom warning and critical text. The ordinary colours stay as
    /// they are, so this only checks the stronger pair.
    func testIncreasedContrastTextClearsFourAndAHalfToOneOnALightPanel() {
        let white = NSColor(red: 1, green: 1, blue: 1, alpha: 1)
        let card = NSColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1)
        for severity in [WidgetData.MeterSeverity.warning, .critical] {
            let text = Theme.severityTextNSColor(severity, increasesContrast: true)
            XCTAssertGreaterThanOrEqual(Self.contrast(text, over: white), 4.5, "\(severity) on white")
            XCTAssertGreaterThanOrEqual(Self.contrast(text, over: card), 4.5, "\(severity) on a light card")
        }
    }

    /// Solid is the accessibility choice, so its body text must clear WCAG AA in both appearances.
    func testBodyTextOnTheSolidPanelClearsFourAndAHalfToOne() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = NSAppearance(named: name)!
            var ratio: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                ratio = Self.contrast(NSColor.labelColor, over: NSColor.windowBackgroundColor)
            }
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name.rawValue): \(ratio):1")
        }
    }

    /// The WCAG contrast ratio of `foreground`, composited over the opaque `background`.
    static func contrast(_ foreground: NSColor, over background: NSColor) -> CGFloat {
        let back = background.usingColorSpace(.sRGB)!
        let fore = foreground.usingColorSpace(.sRGB)!
        let alpha = fore.alphaComponent
        let blended = [
            fore.redComponent * alpha + back.redComponent * (1 - alpha),
            fore.greenComponent * alpha + back.greenComponent * (1 - alpha),
            fore.blueComponent * alpha + back.blueComponent * (1 - alpha),
        ]
        let lighter = max(luminance(blended), luminance([back.redComponent, back.greenComponent, back.blueComponent]))
        let darker = min(luminance(blended), luminance([back.redComponent, back.greenComponent, back.blueComponent]))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func luminance(_ rgb: [CGFloat]) -> CGFloat {
        let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}

/// The panel's shell: the system material as the content view, the dashboard inside it, and the
/// plain content view back again for Solid, without the hosting view ever becoming the content view.
@MainActor
final class PopoverBackgroundPanelTests: QuietWindowTestCase {
    func testTheSystemBackdropHostsTheDashboardInsideTheMaterialShell() throws {
        let panel = QuietMenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 300))
        let hosting = NSHostingView(rootView: Color.clear)
        panel.host(hosting, over: .system)

        let shell = try XCTUnwrap(panel.contentView)
        XCTAssertEqual(PopoverBackdropShell.backdrop(of: shell), .system)
        XCTAssertFalse(shell === hosting)
        XCTAssertTrue(hosting.superview === PopoverBackdropShell.hostParent(of: shell), "content goes inside the shell")
        XCTAssertFalse(hosting.superview === shell.superview, "never beside the shell as a sibling")
        if #available(macOS 27.0, *) {
            let glass = try XCTUnwrap(shell as? NSGlassEffectView)
            XCTAssertEqual(glass.cornerRadius, MenuBarPanel.cornerRadius)
            XCTAssertTrue(glass.contentView === hosting.superview)
        } else {
            let material = try XCTUnwrap(shell as? NSVisualEffectView)
            XCTAssertEqual(material.material, .menu)
            XCTAssertEqual(material.blendingMode, .behindWindow)
            XCTAssertEqual(material.state, .active)
            XCTAssertNotNil(material.maskImage, "the blur is shaped to the panel's corners")
        }

        panel.setContentSize(NSSize(width: PanelMetrics.width, height: 500))
        panel.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(hosting.frame, hosting.superview?.bounds)
        XCTAssertEqual(hosting.superview?.bounds.size, panel.contentView?.bounds.size, "the dashboard fills the panel")
    }

    func testSwitchingBackToSolidRestoresThePlainContentView() {
        let panel = QuietMenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 300))
        let hosting = NSHostingView(rootView: Color.clear)
        panel.host(hosting, over: .system)
        panel.host(hosting, over: .solid)

        XCTAssertEqual(panel.contentView.map(PopoverBackdropShell.backdrop(of:)), .solid)
        XCTAssertTrue(hosting.superview === panel.contentView)
        XCTAssertEqual(hosting.frame, panel.contentView?.bounds)
    }

    func testHostingAgainOverTheSameBackdropKeepsTheShell() {
        let panel = QuietMenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 300))
        let hosting = NSHostingView(rootView: Color.clear)
        panel.host(hosting, over: .system)
        let shell = panel.contentView
        panel.host(hosting, over: .system)
        XCTAssertTrue(panel.contentView === shell)
        XCTAssertEqual(PopoverBackdropShell.hostParent(of: shell!).subviews.filter { $0 === hosting }.count, 1)
    }

    /// Over the system material the bars hide scrolled content without a second, in-window layer of
    /// material (glass on glass), and without painting the solid panel's color.
    func testTheBarsNeverStackAnInWindowMaterialOverTheSystemBackdrop() async throws {
        let barHeight: CGFloat = 30
        let page = PopoverScrollView { Color.black.frame(height: 1_000) }
            .panelBars { Color.clear.frame(height: barHeight) } bottom: { Color.clear.frame(height: barHeight) }
            .environment(\.popoverBackdrop, .system)
        let (_, host) = show(page, in: .borderless, size: CGSize(width: 200, height: 200))
        let scroller = try XCTUnwrap(scrollViews(in: host).first)
        scroller.contentView.scroll(to: NSPoint(x: 0, y: scroller.contentView.bounds.minY + 100))
        scroller.reflectScrolledClipView(scroller.contentView)
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()

        XCTAssertFalse(views(in: host).contains { String(describing: type(of: $0)).contains("FrostView") },
                       "no in-window frost over the shell")
        let materials = views(in: host).compactMap { $0 as? NSVisualEffectView }
        if #unavailable(macOS 27) {
            XCTAssertFalse(materials.contains { $0.blendingMode == .withinWindow }, "no in-window material over the shell")
            let topBar = NSRect(x: 0, y: host.isFlipped ? 0 : host.bounds.maxY - barHeight, width: host.bounds.width, height: barHeight)
            XCTAssertTrue(materials.contains { material in
                material.blendingMode == .behindWindow && material.convert(material.bounds, to: host).contains(topBar)
            }, "the top bar hides content behind the shell's own material")
        }
    }

    /// Settings > Appearance shows the pick right after Theme, read from the same defaults key.
    func testAppearanceShowsTheBackgroundPickAfterTheme() async throws {
        NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        defer { NSApplication.shared.setValue(false, forKey: "accessibilityEnhancedUserInterface") }
        let defaults = isolatedDefaults()
        defaults.set(PopoverBackgroundStyle.solid.rawValue, forKey: PopoverBackgroundStyle.key)
        let container = AppContainer.forTesting(accounts: AccountStore(defaults: defaults, vault: InMemoryCredentialVault()), defaults: defaults)
        container.popover.screen = .settings
        container.popover.settingsTab = .display
        let settings = SettingsScreen()
            .defaultAppStorage(defaults)
            .environment(container)
            .environment(container.layout)
            .environment(container.popover)
            .environment(container.dataStore)
            .environment(UpdaterController())
        let (window, host) = show(settings, size: CGSize(width: PanelMetrics.width, height: 900))
        defer { window.close() }
        func pickers(in element: Any) -> [String] {
            guard let node = element as? NSObject else { return [] }
            let value = node.value(forKey: "accessibilityRole") as? String == NSAccessibility.Role.popUpButton.rawValue
                ? node.value(forKey: "accessibilityValue") as? String : nil
            return [value].compactMap { $0 } + (node.value(forKey: "accessibilityChildren") as? [Any] ?? []).flatMap(pickers)
        }
        try await waitUntil { pickers(in: host).contains(AppearanceSetting.system.label) }
        let shown = pickers(in: host)
        let theme = try XCTUnwrap(shown.firstIndex(of: AppearanceSetting.system.label))
        XCTAssertEqual(shown.dropFirst(theme + 1).first, PopoverBackgroundStyle.solid.label)
    }

    private func views(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(views)
    }
}

/// A display setting the test flips after the store has captured it.
@MainActor
private final class DisplayBox {
    var value = DisplayAccessibility()
}
