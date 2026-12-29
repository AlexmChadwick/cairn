import AppKit
import SwiftUI
import XCTest
@testable import Cairn

/// Offscreen renders of the popover, empty dashboard, and menu bar icons.
/// Uses ImageRenderer and MenuBarStripRenderer only: no windows, no status item, no app activation.
@MainActor
final class MacUISnapshotTests: XCTestCase {
    func testNoDataValueIsPlainAscii() {
        XCTAssertEqual(WidgetData.noDataValue, "No data")
        XCTAssertFalse(WidgetData.noDataValue.contains("\u{2014}"))
        XCTAssertFalse(WidgetData.noDataValue.contains("\u{2013}"))
        XCTAssertEqual(WidgetData.noDataDetail, "No data")
    }

    func testMenuBarAndPopoverRenderOffscreen() throws {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let claude = Provider(id: "claude", kind: .claude)
        let cursor = Provider(id: "cursor", kind: .cursor)
        let chatgpt = Provider(id: "chatgpt", kind: .codex)

        func line(_ provider: Provider, _ title: String, used: Double, hasData: Bool = true, resetsIn: TimeInterval = 3 * 86_400) -> DashboardLine {
            var data = WidgetData(title: title, kind: .percent, used: used, limit: 100)
            data.hasData = hasData
            if hasData {
                data.resetsAt = now.addingTimeInterval(resetsIn)
                data.periodDurationMs = Int(7 * 86_400 * 1000)
            }
            return DashboardLine(
                descriptor: WidgetDescriptor(provider: provider, key: title, metricLabel: title, sample: data),
                data: data
            )
        }

        let cursorFast = line(cursor, "Fast Requests", used: 35)
        let session = line(chatgpt, "Session", used: 22, resetsIn: 2 * 3_600)
        let weekly = line(claude, "Weekly", used: 93)
        let usedUp = line(chatgpt, "Weekly", used: 100)
        let board = PriorityBoard.make(
            accounts: [
                DashboardAccount(provider: cursor, lines: [cursorFast]),
                DashboardAccount(provider: chatgpt, lines: [session, usedUp]),
                DashboardAccount(provider: claude, lines: [weekly]),
            ],
            pinned: [cursorFast.id],
            now: now
        )
        XCTAssertFalse(board.usedUp.isEmpty, "used-up weekly should appear on the popover board")

        let textContent = MenuBarContentBuilder.build(board: board, limit: .upToFour, alwaysShows: true)
        var barsContent = textContent
        barsContent.style = .bars

        let noDataLine = line(claude, "Weekly", used: 0, hasData: false)
        let noDataBoard = PriorityBoard.make(
            accounts: [DashboardAccount(provider: claude, lines: [noDataLine])],
            pinned: [noDataLine.id],
            now: now
        )
        let noDataContent = MenuBarContentBuilder.build(board: noDataBoard, limit: .upToOne, alwaysShows: true)
        XCTAssertEqual(noDataContent.items.map(\.value), [WidgetData.noDataValue])

        let usedUpBars = MenuBarContent(
            items: [
                MenuBarContent.Item(id: "cursor.fast", provider: cursor, label: "Fast Requests", shortLabel: "Fast Requests", value: "65%", barFraction: 0.65),
                MenuBarContent.Item(id: "chatgpt.session", provider: chatgpt, label: "Session", shortLabel: "Session", value: "78%", barFraction: 0.78),
                MenuBarContent.Item(id: "claude.weekly", provider: claude, label: "Weekly", shortLabel: "Weekly", value: "7%", barFraction: 0.07),
                MenuBarContent.Item(id: "chatgpt.weekly", provider: chatgpt, label: "Weekly", shortLabel: "Weekly", value: "Used Up", barFraction: 0),
            ],
            style: .bars
        )
        let fiveBars = MenuBarContent(
            items: [
                MenuBarContent.Item(id: "cursor.fast", provider: cursor, label: "Fast Requests", shortLabel: "Fast Requests", value: "65%", barFraction: 0.65),
                MenuBarContent.Item(id: "chatgpt.session", provider: chatgpt, label: "Session", shortLabel: "Session", value: "78%", barFraction: 0.78),
                MenuBarContent.Item(id: "claude.weekly", provider: claude, label: "Weekly", shortLabel: "Weekly", value: "7%", barFraction: 0.07),
                MenuBarContent.Item(id: "chatgpt.weekly", provider: chatgpt, label: "Weekly", shortLabel: "Weekly", value: "Used Up", barFraction: 0),
                MenuBarContent.Item(id: "cursor.extra", provider: cursor, label: "Extra", shortLabel: "Extra", value: "40%", barFraction: 0.40),
            ],
            style: .bars
        )
        XCTAssertEqual(fiveBars.bars.count, 5)
        let oneBars = MenuBarContent(items: Array(fiveBars.items.prefix(1)), style: .bars)
        let twoBars = MenuBarContent(items: Array(fiveBars.items.prefix(2)), style: .bars)
        let threeBars = MenuBarContent(items: Array(fiveBars.items.prefix(3)), style: .bars)
        let fourBars = MenuBarContent(items: Array(fiveBars.items.prefix(4)), style: .bars)

        let textImage = try XCTUnwrap(MenuBarStripRenderer.image(for: textContent))
        let barsImage = try XCTUnwrap(MenuBarStripRenderer.image(for: barsContent))
        let noDataImage = try XCTUnwrap(MenuBarStripRenderer.image(for: noDataContent))
        let usedUpImage = try XCTUnwrap(MenuBarStripRenderer.image(for: usedUpBars))
        let fiveImage = try XCTUnwrap(MenuBarStripRenderer.image(for: fiveBars))
        let oneImage = try XCTUnwrap(MenuBarStripRenderer.image(for: oneBars))
        let twoImage = try XCTUnwrap(MenuBarStripRenderer.image(for: twoBars))
        let threeImage = try XCTUnwrap(MenuBarStripRenderer.image(for: threeBars))
        let fourImage = try XCTUnwrap(MenuBarStripRenderer.image(for: fourBars))
        XCTAssertGreaterThan(textImage.size.width, 0)
        XCTAssertGreaterThan(barsImage.size.width, 0)
        XCTAssertTrue(barsImage.isTemplate)
        XCTAssertGreaterThan(usedUpImage.size.width, 0)
        XCTAssertEqual(fiveImage.size, NSSize(width: 18, height: 18))

        let defaults = UserDefaults(suiteName: "cairn.tests.macui.\(UUID().uuidString)")!
        defaults.removeObject(forKey: "cairn.settings.schemaVersion")
        let emptyDashboard = EmptyDashboardView(defaults: defaults, addAccount: {})

        let popover = popoverChrome(PriorityBoardList(board: board, now: now))

        guard let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"], !root.isEmpty else {
            // Still prove the offscreen renders produced images; skip writing files in a normal test run.
            let emptyLight = try XCTUnwrap(render(emptyDashboard, width: PanelMetrics.width, scheme: .light))
            XCTAssertGreaterThan(emptyLight.size.width, 0)
            return
        }

        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        func write(_ name: String, _ image: NSImage) throws {
            let url = directory.appendingPathComponent("\(name).png")
            let data = try XCTUnwrap(pngData(image), "no PNG for \(name)")
            try data.write(to: url)
            XCTAssertGreaterThan(data.count, 200, name)
        }

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let tag = scheme == .light ? "light" : "dark"
            try write("mac-popover-\(tag)", render(popover, width: PanelMetrics.width + 8, scheme: scheme))
            try write("mac-empty-dashboard-\(tag)", render(emptyDashboard, width: PanelMetrics.width, scheme: scheme))
            try write("mac-menubar-text-\(tag)", plate(textImage, scheme: scheme))
            try write("mac-menubar-bars-\(tag)", plate(barsImage, scheme: scheme, square: true))
            try write("mac-menubar-nodata-\(tag)", plate(noDataImage, scheme: scheme))
            try write("mac-menubar-usedup-bars-\(tag)", plate(usedUpImage, scheme: scheme, square: true))
            try write("mac-menubar-bars1-\(tag)", plate(oneImage, scheme: scheme, square: true))
            try write("mac-menubar-bars2-\(tag)", plate(twoImage, scheme: scheme, square: true))
            try write("mac-menubar-bars3-\(tag)", plate(threeImage, scheme: scheme, square: true))
            try write("mac-menubar-bars4-\(tag)", plate(fourImage, scheme: scheme, square: true))
            try write("mac-menubar-bars5-\(tag)", plate(fiveImage, scheme: scheme, square: true))
            try write("mac-menubar-bars5-zoom-\(tag)", plate(fiveImage, scheme: scheme, square: true, zoom: 4))
            try write("mac-menubar-bars1-zoom8-\(tag)", plate(oneImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-bars2-zoom8-\(tag)", plate(twoImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-bars3-zoom8-\(tag)", plate(threeImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-bars4-zoom8-\(tag)", plate(fourImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-bars5-zoom8-\(tag)", plate(fiveImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-usedup-bars-zoom8-\(tag)", plate(usedUpImage, scheme: scheme, square: true, zoom: 8))
            try write("mac-menubar-nodata-zoom8-\(tag)", plate(noDataImage, scheme: scheme, zoom: 8))
        }
    }

    private func popoverChrome<Content: View>(_ content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Cairn")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider()
            content
                .padding(PanelMetrics.margin)
        }
        .frame(width: PanelMetrics.width)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        .padding(16)
    }

    private func render(_ view: some View, width: CGFloat, scheme: ColorScheme) throws -> NSImage {
        let backdrop = scheme == .dark ? Color(white: 0.12) : Color(white: 0.88)
        let content = view
            .environment(\.colorScheme, scheme)
            .preferredColorScheme(scheme)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background(backdrop)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(width: width + 24, height: nil)
        return try XCTUnwrap(renderer.nsImage, "ImageRenderer produced no image")
    }

    private func plate(_ template: NSImage, scheme: ColorScheme, square: Bool = false, zoom: CGFloat = 1) throws -> NSImage {
        let ink = scheme == .dark ? Color.white : Color.black
        let bar = scheme == .dark ? Color(white: 0.16) : Color(white: 0.86)
        let height: CGFloat = 36 * zoom
        let width = square ? height + 16 * zoom : max(template.size.width * zoom + 24 * zoom, 80 * zoom)
        let content = ZStack {
            bar
            Image(nsImage: template)
                .renderingMode(.template)
                .resizable()
                .interpolation(.none)
                .frame(width: template.size.width * zoom, height: template.size.height * zoom)
                .foregroundStyle(ink)
        }
        .frame(width: width, height: height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(width: width, height: height)
        return try XCTUnwrap(renderer.nsImage, "menu bar plate produced no image")
    }

    private func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
