import AppKit

/// Presents the standard macOS About panel for the footer menu's "About Cairn" item.
///
/// As a menu-bar accessory app, Cairn is not the active app while the popover is showing, so the
/// app is activated first. Otherwise the panel would open behind whatever app currently owns the
/// foreground. The panel pulls the app icon, name, and version (`CFBundleShortVersionString`, the
/// same string `AppInfo.version` surfaces in the footer) straight from the bundle; we only supply the
/// credits line, crediting the upstream project and linking the GitHub repo.
enum AboutPanel {
    @MainActor
    static func present() {
        NSApp.activate(ignoringOtherApps: true)
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private static var credits: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]

        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(string: "An independent fork of ", attributes: base))
        credits.append(link("OpenUsage", "https://github.com/robinebers/openusage", base: base))
        credits.append(NSAttributedString(string: " by Robin Ebers", attributes: base))
        credits.append(NSAttributedString(string: "\n\nOpen source on ", attributes: base))
        credits.append(link("GitHub", "https://github.com/AlexmChadwick/cairn", base: base))
        return credits
    }

    private static func link(_ text: String, _ urlString: String, base: [NSAttributedString.Key: Any]) -> NSAttributedString {
        var attributes = base
        if let url = URL(string: urlString) {
            attributes[.link] = url
        }
        return NSAttributedString(string: text, attributes: attributes)
    }
}
