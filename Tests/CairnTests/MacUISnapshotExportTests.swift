#if DEBUG || CAIRN_DEVELOPMENT
import AppKit
import SwiftUI
import XCTest
@testable import Cairn

/// PNG exports of Import from OpenUsage, Settings' Import and Background rows, and the popover on
/// each Background, light and dark. They write into `$CAIRN_SHOTS_DIR` and skip without it. Unlike
/// `MacUISnapshotTests` these host real AppKit controls (pickers, buttons, the backdrop shell), which
/// `ImageRenderer` can't draw, so each view goes into a quiet offscreen window and is read back with
/// `cacheDisplay`. Every account, default, Keychain item, and home folder is a throwaway or a fixture.
@MainActor
final class MacUISnapshotExportTests: QuietWindowTestCase {
    /// The fixture checked in under `script/fixtures/openusage-import`.
    private static let importFixture = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "script/fixtures/openusage-import", directoryHint: .isDirectory)

    private static let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]

    func testExportsTheImportPromptPreviewAndResult() async throws {
        let directory = try shotsDirectory()
        for appearance in Self.appearances {
            let tag = appearance == .aqua ? "light" : "dark"
            let flow = try importFlow()
            XCTAssertEqual(flow.phase, .preview)

            let prompt = OpenUsageImportPromptView(makeFlow: { flow }, answer: {}, close: {}, resize: { _ in })
                .clipShape(RoundedRectangle(cornerRadius: MenuBarPanel.cornerRadius, style: .continuous))
            try write("mac-import-prompt-\(tag)", await capture(prompt, appearance: appearance, width: OpenUsageImportSheet.width), to: directory)

            let sheet = OpenUsageImportSheet(flow: flow, close: {}).background(Theme.panelBody)
            try write("mac-import-preview-\(tag)", await capture(sheet, appearance: appearance, width: OpenUsageImportSheet.width), to: directory)

            await flow.importNow()
            guard case .result = flow.phase else { return XCTFail("the fixture import ends on its result") }
            try write("mac-import-result-\(tag)", await capture(sheet, appearance: appearance, width: OpenUsageImportSheet.width), to: directory)
        }
    }

    func testExportsTheSettingsImportRow() async throws {
        let directory = try shotsDirectory()
        for appearance in Self.appearances {
            let tag = appearance == .aqua ? "light" : "dark"
            let defaults = isolatedDefaults()
            let container = AppContainer.forTesting(accounts: AccountStore(defaults: defaults, vault: InMemoryCredentialVault()), defaults: defaults)
            // The row alone in Settings' grouped form: its live check never passes in a test process.
            let row = Form { OpenUsageImportSettingsRow(isOffered: true) }
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .defaultAppStorage(defaults)
                .environment(container)
                .background(Theme.panelBody)
            let shot = try await capture(row, appearance: appearance, width: PanelMetrics.width, height: 170, in: .panel)
            try write("mac-settings-import-row-\(tag)", shot, to: directory)
        }
    }

    func testExportsTheSettingsBackgroundRow() async throws {
        let directory = try shotsDirectory()
        let cases: [(name: String, style: PopoverBackgroundStyle, display: DisplayAccessibility)] = [
            ("system", .system, DisplayAccessibility()),
            ("solid", .solid, DisplayAccessibility()),
            ("forced-rt", .system, DisplayAccessibility(reducesTransparency: true)),
            ("forced-ic", .system, DisplayAccessibility(increasesContrast: true)),
            ("forced-both", .system, DisplayAccessibility(reducesTransparency: true, increasesContrast: true)),
        ]
        for appearance in Self.appearances {
            let tag = appearance == .aqua ? "light" : "dark"
            for shot in cases {
                let defaults = isolatedDefaults()
                defaults.set(shot.style.rawValue, forKey: PopoverBackgroundStyle.key)
                let display = shot.display
                // The accessibility state comes from the store's injected reading, never the Mac's.
                let background = PopoverBackgroundStore(defaults: defaults, display: { display })
                XCTAssertEqual(background.fallbackNote != nil, display.prefersOpaqueBackgrounds, shot.name)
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
                    .environment(background)
                    .modifier(PopoverBackdropEnvironment(store: background))
                    .background(Theme.panelBody)
                let image = try await capture(settings, appearance: appearance, width: PanelMetrics.width, height: 900, in: .panel)
                try write("mac-settings-background-\(shot.name)-\(tag)", image, to: directory)
            }
        }
    }

    func testExportsTheSolidPopover() async throws {
        let directory = try shotsDirectory()
        for appearance in Self.appearances {
            let tag = appearance == .aqua ? "light" : "dark"
            try write("mac-popover-solid-\(tag)", await popover(.solid, appearance: appearance), to: directory)
            try write("mac-popover-solid-ax5-\(tag)", await popover(.solid, appearance: appearance, typeSize: .accessibility5), to: directory)
        }
    }

    /// Offscreen, the system shell draws without what is behind the window: the real blur (or Liquid
    /// Glass from macOS 27) only shows live, in the running app's popover.
    func testExportsTheSystemPopoverOffscreen() async throws {
        let directory = try shotsDirectory()
        for appearance in Self.appearances {
            let tag = appearance == .aqua ? "light" : "dark"
            try write("mac-popover-system-offscreen-\(tag)", await popover(.system, appearance: appearance), to: directory)
        }
    }

    // MARK: - Hosting

    private func shotsDirectory() throws -> URL {
        guard let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"], !root.isEmpty else {
            throw XCTSkip("set CAIRN_SHOTS_DIR to export the Mac snapshots")
        }
        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func write(_ name: String, _ data: Data, to directory: URL) throws {
        try data.write(to: directory.appendingPathComponent("\(name).png"))
        XCTAssertGreaterThan(data.count, 200, name)
    }

    /// Import from OpenUsage over the checked-in fixture: its own in-memory Keychain, a throwaway
    /// Cairn store and defaults, and a temporary home for any copied proxy config.
    private func importFlow() throws -> OpenUsageImportFlow {
        let source = OpenUsageImportFixture(folder: Self.importFixture).source()
        XCTAssertTrue(OpenUsageImport.isPresent(in: source), "the fixture folder is missing")
        let (store, _, cairn) = makeCairnStore()
        return OpenUsageImportFlow(store: store, source: source, cairnDefaults: cairn, cairnHome: try makeFixtureHome())
    }

    /// `view` in a quiet offscreen window, read back once it settles. Without a height it takes the
    /// height its content asks for.
    private func capture(
        _ view: some View,
        appearance: NSAppearance.Name,
        width: CGFloat,
        height: CGFloat? = nil,
        in kind: QuietHost = .borderless
    ) async throws -> Data {
        let scheme: ColorScheme = appearance == .darkAqua ? .dark : .light
        let content = view.environment(\.colorScheme, scheme)
        let (window, host) = show(content, in: kind, appearance: appearance, size: CGSize(width: width, height: height ?? 900))
        defer { window.close() }
        try await settle(host)
        if height == nil {
            let fitting = host.fittingSize.height.rounded(.up)
            window.setContentSize(NSSize(width: width, height: max(fitting, 1)))
            try await settle(host)
        }
        return try pixels(of: host)
    }

    private func settle(_ view: NSView) async throws {
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        view.layoutSubtreeIfNeeded()
    }

    /// The popover as `StatusItemController` hosts it, on All Usage so the provider section headers
    /// and the Priority / All Usage control both show, with two accounts' worth of usage. The panel
    /// takes the height the dashboard asks for, and the shell (the system material or the plain
    /// content view) is what gets read back.
    private func popover(
        _ style: PopoverBackgroundStyle,
        appearance: NSAppearance.Name,
        typeSize: DynamicTypeSize = .large
    ) async throws -> Data {
        let defaults = isolatedDefaults()
        defaults.set(style.rawValue, forKey: PopoverBackgroundStyle.key)
        defaults.set(DashboardTab.allUsage.rawValue, forKey: DashboardTab.defaultKey)
        let background = PopoverBackgroundStore(defaults: defaults, display: { DisplayAccessibility() })
        XCTAssertEqual(background.backdrop.rawValue, style.rawValue)
        // Every request hangs, so no placeholder token reaches a provider and the usage set below stays.
        let http = RoutingHTTPClient { _ in
            try await Task.sleep(for: .seconds(600))
            return .json("{}", status: 503)
        }
        let store = AccountStore(defaults: defaults, vault: InMemoryCredentialVault())
        let container = AppContainer.forTesting(accounts: store, defaults: defaults, http: http)
        let accounts = [
            store.add(kind: .claude, label: "Work", credential: Self.fakeOAuth(identity: "work")),
            store.add(kind: .codex, label: "Personal", credential: Self.fakeOAuth(identity: "personal")),
        ]
        for _ in 0..<400 where container.layout.displayGroups.count < accounts.count { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(container.layout.displayGroups.count, accounts.count, "the accounts never reached the dashboard")
        let usages: [(plan: String, session: Double, weekly: Double)] = [("Max", 34, 71), ("Plus", 12, 88)]
        for (account, usage) in zip(accounts, usages) {
            container.dataStore.snapshots[account.cardID] = ProviderSnapshot(
                providerID: account.cardID, displayName: account.kind.displayName, plan: usage.plan,
                lines: [
                    .progress(label: "Session", used: usage.session, limit: 100, format: .percent,
                              resetsAt: Date().addingTimeInterval(2 * 3_600), periodDurationMs: 5 * 3_600_000),
                    .progress(label: "Weekly", used: usage.weekly, limit: 100, format: .percent,
                              resetsAt: Date().addingTimeInterval(3 * 86_400), periodDurationMs: 7 * 86_400_000),
                ]
            )
        }

        let scheme: ColorScheme = appearance == .darkAqua ? .dark : .light
        let hosting = NSHostingView(rootView: AnyView(
            DashboardView()
                .defaultAppStorage(defaults)
                .environment(\.reduceAnimations, true)
                .environment(container)
                .environment(container.layout)
                .environment(container.popover)
                .environment(container.dataStore)
                .environment(container.renaming)
                .environment(UpdaterController())
                .environment(background)
                .modifier(PopoverBackdropEnvironment(store: background))
                // macOS may not scale system text styles for this the way iOS does; see AddAccountSheetTests.
                .environment(\.dynamicTypeSize, typeSize)
                .environment(\.colorScheme, scheme)
        ))
        let panel = QuietMenuBarPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 600))
        panel.appearance = NSAppearance(named: appearance)
        panel.host(hosting, over: background.backdrop)
        MenuBarPopover.applyHeight = { [weak panel] height in
            panel?.setContentSize(NSSize(width: PanelMetrics.width, height: min(height, 1_200)))
        }
        addTeardownBlock {
            MenuBarPopover.applyHeight = nil
            MenuBarPopover.clampHeight = nil
        }
        QuietTestProcess.show(panel, in: self)
        defer {
            MenuBarPopover.applyHeight = nil
            panel.close()
        }
        container.popover.show(dashboardTab: .allUsage)
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(600))
        let shell = try XCTUnwrap(panel.contentView)
        try await settle(shell)
        return try pixels(of: shell)
    }
}
#endif
