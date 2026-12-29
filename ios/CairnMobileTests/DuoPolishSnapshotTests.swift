import SwiftUI
import UIKit
import WidgetKit
import XCTest
@testable import CairnMobile

#if DEBUG
@MainActor
final class DuoPolishSnapshotTests: XCTestCase {
    func testRenderPolishedStatesWhenAShotsDirectoryIsSet() throws {
        let root = ProcessInfo.processInfo.environment["CAIRN_SHOTS_DIR"].flatMap { $0.isEmpty ? nil : $0 }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cairn-duo-polish").path
        let directory = URL(fileURLWithPath: root, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let now = Date(timeIntervalSince1970: 1_783_888_800)
        let combined = CombinedUsage(
            today: CombinedUsage.Day(date: "2026-11-09", tokens: 58_342, spend: 1_248.4),
            yesterday: CombinedUsage.Day(date: "2026-11-08", tokens: 12_000, spend: 24.1),
            last30Spend: 4_120.06,
            last30Tokens: 2_310_884,
            trend: []
        )
        let banner = StatusBanner(
            text: "iCloud is temporarily unavailable. Cairn will try again when you reopen it, or tap Refresh.",
            symbol: "exclamationmark.triangle.fill",
            tone: .warning
        )
        let offlineBanner = StatusBanner(
            text: "Cairn is offline. Showing the last reading from iCloud.",
            symbol: "icloud.slash",
            tone: .offline
        )
        let waiting = PriorityList(board: PhoneBoard(
            pinned: [], runningOut: [], useItOrLoseIt: [], usedUp: [], notices: [],
            waiting: [PhoneNotice(
                id: "ollama", providerKind: "ollama", providerName: "Ollama",
                accountLabel: nil, message: "Waiting for Usage"
            )],
            showsClear: false, hasReportedLimits: false
        ))
        let session = UsageSession()
        session.toggleExpanded("claude")
        let list = AllUsageList(
            cards: [usageCard],
            session: session,
            deviceID: "alex-mbp"
        )
        let noData = UsageEntry(
            date: now,
            usage: WidgetUsage(
                today: nil, yesterday: nil, last30Spend: nil, last30Tokens: 0,
                trend: [], partial: true, fetchedAt: now.addingTimeInterval(-86_400)
            ),
            notice: nil, mode: .cost, stale: true
        )
        let signedOut = UsageEntry(date: now, usage: nil, notice: .signedOut, mode: .cost, stale: false)

        struct Shot {
            var name: String
            var size: CGSize
            var scheme: ColorScheme
            var type: DynamicTypeSize = .large
            var view: AnyView
            var minBytes: Int = 800
        }
        let shots: [Shot] = [
            Shot(name: "banner-warning-light", size: CGSize(width: 360, height: 88), scheme: .light, view: AnyView(banner)),
            Shot(name: "banner-warning-dark", size: CGSize(width: 360, height: 88), scheme: .dark, view: AnyView(banner)),
            Shot(name: "banner-offline-light", size: CGSize(width: 360, height: 88), scheme: .light, view: AnyView(offlineBanner)),
            Shot(name: "banner-offline-dark", size: CGSize(width: 360, height: 88), scheme: .dark, view: AnyView(offlineBanner)),
            Shot(name: "waiting-row-light", size: CGSize(width: 360, height: 72), scheme: .light, view: AnyView(waiting)),
            Shot(name: "waiting-row-ax-light", size: CGSize(width: 466, height: 220), scheme: .light, type: .accessibility5, view: AnyView(waiting), minBytes: 400),
            Shot(
                name: "aggregate-ax-light",
                size: CGSize(width: 466, height: 720),
                scheme: .light,
                type: .accessibility5,
                view: AnyView(
                    AggregateHeader(combined: combined, columns: 3, hingeOffset: 0)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                ),
                minBytes: 80_000
            ),
            Shot(
                name: "all-usage-ax-light",
                size: CGSize(width: 466, height: 900),
                scheme: .light,
                type: .accessibility5,
                view: AnyView(
                    list
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                ),
                minBytes: 80_000
            ),
            Shot(
                name: "widget-no-data-light",
                size: CGSize(width: 170, height: 170),
                scheme: .light,
                view: AnyView(UsageWidgetView(entry: noData, familyOverride: .systemSmall, snapshotReferenceDate: now))
            ),
            Shot(
                name: "widget-signed-out-light",
                size: CGSize(width: 170, height: 170),
                scheme: .light,
                view: AnyView(UsageWidgetView(entry: signedOut, familyOverride: .systemSmall))
            ),
        ]

        var written: [String: Data] = [:]
        for shot in shots {
            let image = try render(shot.view, size: shot.size, scheme: shot.scheme, type: shot.type)
            let url = directory.appendingPathComponent("\(shot.name).png")
            guard let data = image.pngData() else {
                XCTFail("no PNG for \(shot.name)")
                continue
            }
            try data.write(to: url)
            XCTAssertGreaterThan(data.count, shot.minBytes, shot.name)
            written[shot.name] = data
        }
        let regular = try XCTUnwrap(written["waiting-row-light"])
        let ax = try XCTUnwrap(written["waiting-row-ax-light"])
        XCTAssertNotEqual(regular, ax, "accessibility text size should change the waiting row")
        let bannerLight = try XCTUnwrap(written["banner-warning-light"])
        let bannerDark = try XCTUnwrap(written["banner-warning-dark"])
        XCTAssertNotEqual(bannerLight, bannerDark)
        let offlineLight = try XCTUnwrap(written["banner-offline-light"])
        let offlineDark = try XCTUnwrap(written["banner-offline-dark"])
        XCTAssertNotEqual(offlineLight, offlineDark)

        // 12 pt of snapshot padding at 2x is 24 px. Allow a little antialiasing.
        for name in ["aggregate-ax-light", "all-usage-ax-light", "waiting-row-ax-light"] {
            let data = try XCTUnwrap(written[name], name)
            let image = try XCTUnwrap(UIImage(data: data), name)
            let leading = try XCTUnwrap(Self.leadingContentX(image), name)
            XCTAssertGreaterThanOrEqual(leading, 16, "\(name) is clipped on the leading edge (first content at x=\(leading))")
        }
    }

    func testAccessibilityAllUsageFitsTheDuoOuterWidth() throws {
        let containerWidth: CGFloat = 466
        let containerHeight: CGFloat = 1_200
        let session = UsageSession()
        session.toggleExpanded("claude")
        let list = AllUsageList(cards: [usageCard], session: session, deviceID: "alex-mbp")
            .environment(\.dynamicTypeSize, .accessibility5)
            .environment(\.colorScheme, .light)
            .padding(12)
            .frame(width: containerWidth, height: containerHeight, alignment: .topLeading)
            .background(Color(red: 0.95, green: 0.95, blue: 0.97))
            .ignoresSafeArea()
        let host = UIHostingController(rootView: list)
        host.safeAreaRegions = []
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.bounds = CGRect(x: 0, y: 0, width: containerWidth, height: containerHeight)
        let fitting = host.sizeThatFits(
            in: CGSize(width: containerWidth, height: UIView.layoutFittingExpandedSize.height)
        )
        XCTAssertLessThanOrEqual(
            fitting.width,
            containerWidth + 0.5,
            "AX5 All Usage fitting width \(fitting.width) exceeds the Duo outer width"
        )

        let window = SnapshotWindow.placed(size: CGSize(width: containerWidth, height: containerHeight))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: containerWidth, height: containerHeight), format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil

        let leading = try XCTUnwrap(Self.leadingContentX(image), "AX5 All Usage rendered blank")
        // DevicePages uses 12 pt leading padding; at 2x that is 24 px.
        XCTAssertGreaterThanOrEqual(leading, 16, "AX5 All Usage is clipped or overflows the leading edge (x=\(leading))")
        XCTAssertLessThan(image.size.width, containerWidth + 1)
        XCTAssertEqual(image.size.width, containerWidth, accuracy: 0.01)
    }

    private var usageCard: UsageCard {
        UsageCard(
            id: "claude",
            providerKind: "claude",
            providerName: "Claude",
            accountLabel: "alex.example@icloud.com",
            plan: "Max",
            weekly: WeeklyHeadline(
                percentText: "7%",
                track: EmptyBar(fraction: 0.93, isEmptyTrack: false, fadesIcon: false),
                accessibility: "Weekly 7%"
            ),
            meters: [
                UsageMeter(
                    id: "weekly", title: "Weekly allowance for the whole workspace",
                    amount: "7% left", reset: "2d 6h", severity: .critical,
                    fraction: 0.93, paceMark: 0.4, isEmptyTrack: false,
                    accessibility: "Weekly allowance, 7% left, resets 2d 6h"
                )
            ],
            figures: [UsageFigure(id: "balance", title: "Account Balance", text: "$24.50")],
            problem: "The provider needs attention before the next reset.",
            isWaiting: false
        )
    }

    private func render(_ view: some View, size: CGSize, scheme: ColorScheme, type: DynamicTypeSize) throws -> UIImage {
        let backdrop = scheme == .dark
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color(red: 0.95, green: 0.95, blue: 0.97)
        let content = view
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, type)
            .preferredColorScheme(scheme)
            .padding(12)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(backdrop)
            .ignoresSafeArea()
        // Host in a zero-safe-area window placed fully on the visible screen.
        // makeKeyAndVisible plus a frame at (0, 0) on the Cairn Duo put the
        // leading edge under the display inset, so drawHierarchy clipped the
        // first letters. Painting the layer off-screen avoided that clip but
        // flipped the bitmap and dropped glass. This path keeps both.
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.insetsLayoutMarginsFromSafeArea = false
        host.view.bounds = CGRect(origin: .zero, size: size)
        let window = SnapshotWindow.placed(size: size)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        return image
    }

    /// First non-background column, in pixels. AX shots must keep leading padding.
    fileprivate static func leadingContentX(_ image: UIImage, tolerance: UInt8 = 12) -> Int? {
        guard let cg = image.cgImage else { return nil }
        let width = cg.width
        let height = cg.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bgR = bytes[0], bgG = bytes[1], bgB = bytes[2]
        func isContent(_ i: Int) -> Bool {
            let o = i * 4
            let dr = abs(Int(bytes[o]) - Int(bgR))
            let dg = abs(Int(bytes[o + 1]) - Int(bgG))
            let db = abs(Int(bytes[o + 2]) - Int(bgB))
            return dr > Int(tolerance) || dg > Int(tolerance) || db > Int(tolerance)
        }
        for x in 0..<width {
            for y in 0..<height {
                if isContent(y * width + x) { return x }
            }
        }
        return nil
    }

    private enum SnapshotError: Error { case noImage }
}

/// A test window with no safe area, parked fully on-screen so drawHierarchy
/// cannot crop the leading edge the way a (0, 0) key window did on the Duo.
private final class SnapshotWindow: UIWindow {
    override var safeAreaInsets: UIEdgeInsets { .zero }

    static func placed(size: CGSize) -> SnapshotWindow {
        let window: SnapshotWindow
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = SnapshotWindow(windowScene: scene)
            let screen = scene.effectiveGeometry.coordinateSpace.bounds
            let x = max(8, (screen.width - size.width) / 2)
            let y = max(8, min((screen.height - min(size.height, screen.height - 16)) / 2, screen.height - 16))
            window.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        } else {
            window = SnapshotWindow(frame: CGRect(origin: .zero, size: size))
        }
        return window
    }
}
#endif
