import AppKit
import SwiftUI

/// The one-time first-launch prompt: a small floating panel under the menu bar, shown when
/// OpenUsage's data is on this Mac and the user has neither answered the prompt nor imported.
/// Answering it either way records that in Cairn's own defaults, so it never shows again; the
/// General tab keeps the import available.
@MainActor
enum OpenUsageImportPrompt {
    private static var panel: OpenUsageImportPromptPanel?

    static func presentIfNeeded(
        container: AppContainer,
        cairnDefaults: UserDefaults = .standard,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        makeSource: () -> OpenUsageSource = { .live() }
    ) {
        guard panel == nil, OpenUsageImport.isAvailable(bundleIdentifier: bundleIdentifier) else { return }
        let source = makeSource()
        guard OpenUsageImport.shouldPrompt(cairnDefaults: cairnDefaults, source: source) else { return }
        let prompt = OpenUsageImportPromptPanel()
        let answer = { cairnDefaults.set(true, forKey: OpenUsageImport.dismissedKey) }
        let view = OpenUsageImportPromptView(
            // Built only once the user chooses Import…, so showing the prompt reads nothing more than
            // the check above did: no preview, and no 0.7.x key file's contents.
            makeFlow: { .live(container: container, source: source) },
            answer: answer,
            close: { [weak prompt] in
                answer()
                prompt?.orderOut(nil)
                OpenUsageImportPrompt.panel = nil
            },
            resize: { [weak prompt] size in prompt?.fit(size) }
        )
        prompt.host(NSHostingView(rootView: view))
        panel = prompt
        prompt.showUnderMenuBar()
        AppLog.info(.lifecycle, "OpenUsage import: offered the one-time prompt")
    }
}

/// The prompt's window: borderless and rounded like the dashboard's panel, floating, and key-capable
/// without activating the app, so Return, Escape, and the first click all work right away.
final class OpenUsageImportPromptPanel: NSPanel {
    private static let screenInset: CGFloat = 12

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: OpenUsageImportSheet.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        title = "Import from OpenUsage"
        guard let frameView = contentView?.superview else { return }
        frameView.wantsLayer = true
        frameView.layer?.cornerRadius = MenuBarPanel.cornerRadius
        frameView.layer?.cornerCurve = .continuous
        frameView.layer?.masksToBounds = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// A click while the panel isn't key makes it key first, so the click reaches the button under it.
    override func sendEvent(_ event: NSEvent) {
        if !isKeyWindow, [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) {
            makeKey()
        }
        super.sendEvent(event)
    }

    /// Hosted one level below the content view, as `MenuBarPanel` hosts the dashboard, so the hosting
    /// view never resizes the window; `fit` does, as the content reports its size.
    func host(_ view: NSHostingView<some View>) {
        guard let contentView else { return }
        view.sizingOptions = []
        view.frame = contentView.bounds
        view.autoresizingMask = [.width, .height]
        contentView.addSubview(view)
        let fitting = view.fittingSize
        if fitting.height > 0 { setContentSize(NSSize(width: OpenUsageImportSheet.width, height: fitting.height)) }
    }

    /// Resizes to the content, keeping the top-right corner where it is and the panel on screen.
    func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        var next = NSRect(x: frame.maxX - size.width, y: frame.maxY - size.height, width: size.width, height: size.height)
        if let visible = screen?.visibleFrame, next.minY < visible.minY + Self.screenInset {
            next.origin.y = visible.minY + Self.screenInset
        }
        setFrame(next, display: true)
    }

    /// Top right of the screen with the menu bar, under the status items, like the dashboard.
    func showUnderMenuBar() {
        if let visible = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: visible.maxX - frame.width - Self.screenInset, y: visible.maxY - Self.screenInset))
        } else {
            center()
        }
        makeKeyAndOrderFront(nil)
    }
}

/// The prompt's face: what Cairn found, and Not Now or Import. Import builds the flow and turns the
/// panel into the same import sheet the General tab opens; however that ends, the prompt is done.
struct OpenUsageImportPromptView: View {
    /// Reads OpenUsage's data for the preview. Called once, when the user chooses Import….
    let makeFlow: () -> OpenUsageImportFlow
    /// Records the prompt as answered without closing it.
    let answer: () -> Void
    /// Records the prompt as answered and closes the panel.
    let close: () -> Void
    let resize: (CGSize) -> Void
    @State private var flow: OpenUsageImportFlow?

    var body: some View {
        Group {
            if let flow {
                OpenUsageImportSheet(flow: flow, close: close)
            } else {
                ask
            }
        }
        .frame(width: OpenUsageImportSheet.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.panelBody)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { resize($0) }
    }

    private var ask: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                Text("Import from OpenUsage")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Cairn found OpenUsage on this Mac. Bring over its accounts, Priority order, and settings to pick up where you left off. OpenUsage stays as it is.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("You can also import later in Settings.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 22)
            SheetButtons(
                secondary: SheetAction(title: "Not Now", shortcut: .cancelAction, action: close),
                primary: SheetAction(title: "Import…") {
                    answer()
                    flow = makeFlow()
                }
            )
            .padding(.bottom, 20)
        }
        .environment(\.appearsActive, true)
    }
}
