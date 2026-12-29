import SwiftUI
import WidgetKit
import XCTest
@testable import CairnMobile

#if DEBUG
@MainActor
final class WidgetSnapshotTests: XCTestCase {
    func testRenderSampleWidgetsWhenAShotsDirectoryIsSet() throws {
        let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cairn-widget-shots").path
        print("CAIRN_WIDGET_SHOTS=\(root)")
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let result = SampleUsage.fetchResult(now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
        let snapshot = result.devices[0].snapshot
        var bars = PhoneModels.menuBarSlots(snapshot, now: now).map {
            WidgetBar(id: $0.id, title: $0.title, providerName: $0.providerName, fraction: $0.fraction, isEmptyTrack: $0.isEmptyTrack)
        }
        // Evidence pack needs every Home Screen bars family with five rows.
        let pad: [(String, String, Double)] = [
            ("pad.a", "Claude", 0.55), ("pad.b", "Cursor", 0.32), ("pad.c", "ChatGPT", 0.12),
            ("pad.d", "Gemini", 0.0), ("pad.e", "Grok", 0.78),
        ]
        while bars.count < 5 {
            let next = pad[bars.count]
            bars.append(WidgetBar(
                id: next.0, title: "Weekly", providerName: next.1,
                fraction: next.2, isEmptyTrack: next.2 == 0
            ))
        }
        bars = Array(bars.prefix(5))
        let usage = WidgetUsage(combined: result.combined, partial: false, fetchedAt: now)
        let usageEntry = UsageEntry(date: now, usage: usage, notice: nil, mode: .cost, stale: false)
        let barsEntry = BarsEntry(date: now, deviceName: snapshot.deviceName, bars: bars, notice: nil, stale: false)
        let emptyUsage = UsageEntry(date: now, usage: nil, notice: .noRecentUsage, mode: .cost, stale: false)
        let emptyBars = BarsEntry(date: now, deviceName: nil, bars: [], notice: .allClear, stale: false)

        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        struct Shot {
            var name: String
            var size: CGSize
            var family: WidgetFamily
            var scheme: ColorScheme
            var isUsage: Bool
            var empty = false
            var redacted = false
            var minBytes = 1_000
        }

        let shots: [Shot] = [
            Shot(name: "widget-usage-small-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: true),
            Shot(name: "widget-usage-small-dark", size: WidgetBudget.small, family: .systemSmall, scheme: .dark, isUsage: true),
            Shot(name: "widget-usage-medium-light", size: WidgetBudget.medium, family: .systemMedium, scheme: .light, isUsage: true),
            Shot(name: "widget-usage-medium-dark", size: WidgetBudget.medium, family: .systemMedium, scheme: .dark, isUsage: true),
            Shot(name: "widget-usage-lockrect-light", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .light, isUsage: true),
            Shot(name: "widget-usage-lockrect-dark", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .dark, isUsage: true),
            Shot(name: "widget-usage-circular-light", size: WidgetBudget.circular, family: .accessoryCircular, scheme: .light, isUsage: true, minBytes: 400),
            Shot(name: "widget-usage-circular-dark", size: WidgetBudget.circular, family: .accessoryCircular, scheme: .dark, isUsage: true, minBytes: 400),
            Shot(name: "widget-usage-inline-light", size: WidgetBudget.inline, family: .accessoryInline, scheme: .light, isUsage: true, minBytes: 200),
            Shot(name: "widget-usage-inline-dark", size: WidgetBudget.inline, family: .accessoryInline, scheme: .dark, isUsage: true, minBytes: 200),
            Shot(name: "widget-bars-small-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: false),
            Shot(name: "widget-bars-small-dark", size: WidgetBudget.small, family: .systemSmall, scheme: .dark, isUsage: false),
            Shot(name: "widget-bars-medium-light", size: WidgetBudget.medium, family: .systemMedium, scheme: .light, isUsage: false),
            Shot(name: "widget-bars-medium-dark", size: WidgetBudget.medium, family: .systemMedium, scheme: .dark, isUsage: false),
            Shot(name: "widget-bars-lockrect-light", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .light, isUsage: false),
            Shot(name: "widget-bars-lockrect-dark", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .dark, isUsage: false),
            Shot(name: "widget-bars-circular-light", size: WidgetBudget.circular, family: .accessoryCircular, scheme: .light, isUsage: false, minBytes: 400),
            Shot(name: "widget-bars-circular-dark", size: WidgetBudget.circular, family: .accessoryCircular, scheme: .dark, isUsage: false, minBytes: 400),
            Shot(name: "widget-bars-inline-light", size: WidgetBudget.inline, family: .accessoryInline, scheme: .light, isUsage: false, minBytes: 200),
            Shot(name: "widget-bars-inline-dark", size: WidgetBudget.inline, family: .accessoryInline, scheme: .dark, isUsage: false, minBytes: 200),
            Shot(name: "widget-usage-placeholder-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: true, empty: true),
            Shot(name: "widget-usage-redacted-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: true, redacted: true),
            Shot(name: "widget-usage-lockrect-redacted-light", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .light, isUsage: true, redacted: true, minBytes: 400),
            Shot(name: "widget-bars-placeholder-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: false, empty: true),
            Shot(name: "widget-bars-redacted-light", size: WidgetBudget.small, family: .systemSmall, scheme: .light, isUsage: false, redacted: true),
            Shot(name: "widget-bars-lockrect-redacted-light", size: WidgetBudget.rectangular, family: .accessoryRectangular, scheme: .light, isUsage: false, redacted: true, minBytes: 400),
        ]

        var written: [String: Data] = [:]
        for shot in shots {
            let entryUsage = shot.empty ? emptyUsage : usageEntry
            let entryBars = shot.empty ? emptyBars : barsEntry
            let view: AnyView = shot.isUsage
                ? AnyView(UsageWidgetView(entry: entryUsage, familyOverride: shot.family))
                : AnyView(BarsWidgetView(entry: entryBars, familyOverride: shot.family))
            let image = try render(view, family: shot.family, size: shot.size, scheme: shot.scheme, redacted: shot.redacted)
            let url = directory.appendingPathComponent("\(shot.name).png")
            guard let data = image.pngData() else { XCTFail("no PNG for \(shot.name)"); continue }
            try data.write(to: url)
            XCTAssertGreaterThan(data.count, shot.minBytes, shot.name)
            written[shot.name] = data
        }

        let pairs = [
            ("widget-usage-redacted-light", "widget-usage-small-light"),
            ("widget-bars-redacted-light", "widget-bars-small-light"),
            ("widget-usage-lockrect-redacted-light", "widget-usage-lockrect-light"),
            ("widget-bars-lockrect-redacted-light", "widget-bars-lockrect-light"),
        ]
        for (redacted, live) in pairs {
            let redactedData = try XCTUnwrap(written[redacted], redacted)
            let liveData = try XCTUnwrap(written[live], live)
            XCTAssertNotEqual(redactedData, liveData, "\(redacted) must differ from \(live)")
        }
    }

    func testStaleCircularWidgetRendersCleanly() throws {
        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let result = SampleUsage.fetchResult(now: now, timeZone: TimeZone(secondsFromGMT: 0)!)
        let usage = WidgetUsage(combined: result.combined, partial: false, fetchedAt: now.addingTimeInterval(-7_200))
        let staleUsage = UsageEntry(date: now, usage: usage, notice: nil, mode: .cost, stale: true)
        let view = UsageWidgetView(
            entry: staleUsage, familyOverride: .accessoryCircular, snapshotReferenceDate: now
        )
        let image = try render(view, family: .accessoryCircular, size: WidgetBudget.circular, scheme: .dark)
        let data = try XCTUnwrap(image.pngData())
        XCTAssertGreaterThan(data.count, 400)

        var freshView = view
        freshView.entry.stale = false
        let freshImage = try render(freshView, family: .accessoryCircular, size: image.size, scheme: .dark)
        XCTAssertNotEqual(data, try XCTUnwrap(freshImage.pngData()))

        let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cairn-widget-shots").path
        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("widget-usage-circular-stale-dark.png"))
    }

    private func render(
        _ view: some View, family: WidgetFamily, size: CGSize, scheme: ColorScheme, redacted: Bool = false
    ) throws -> UIImage {
        let backdrop = scheme == .dark
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color(red: 0.95, green: 0.95, blue: 0.97)
        // Lock Screen families are already the full slot. Home Screen families are inset by
        // the system content margin, which the widget does not add itself.
        let inset: CGFloat = {
            switch family {
            case .accessoryRectangular, .accessoryCircular, .accessoryInline: return 0
            default: return WidgetBudget.homeContentMargin
            }
        }()
        var content = AnyView(
            view
                .environment(\.colorScheme, scheme)
                .preferredColorScheme(scheme)
                .padding(inset)
                .frame(width: size.width, height: size.height)
                .background(backdrop)
        )
        if redacted {
            content = AnyView(
                content
                    .environment(\.cairnForceRedacted, true)
                    .environment(\.redactionReasons, .placeholder)
                    .redacted(reason: .placeholder)
            )
        }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(size)
        guard let image = renderer.uiImage else { throw SnapshotError.noImage }
        return image
    }

    private enum SnapshotError: Error { case noImage }
}
#endif
