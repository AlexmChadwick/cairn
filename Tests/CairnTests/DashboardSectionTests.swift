import AppKit
import SwiftUI
import XCTest
@testable import Cairn

@MainActor
final class DashboardSectionTests: QuietWindowTestCase {
    /// A limit bar's severity reads only as colour, so the row's VoiceOver value states it. Walking the
    /// real accessibility tree proves the value survives the row's own `children: .combine`.
    func testALimitBarSaysItsStateThroughTheAccessibilityTree() async throws {
        NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        defer { NSApplication.shared.setValue(false, forKey: "accessibilityEnhancedUserInterface") }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func barRow(used: Double, elapsed: Double = 0.9) -> DashboardMetricRow {
            var data = WidgetData(title: "Weekly", kind: .percent, used: used, limit: 100)
            data.displayMode = .remaining
            data.resetsAt = now.addingTimeInterval(7 * 24 * 3600 * (1 - elapsed))
            data.periodDurationMs = Int(7 * 24 * 3600 * 1000)
            return DashboardMetricRow(model: data.dashboardRow(now: now))
        }
        func values(in element: Any) -> [String] {
            guard let node = element as? NSObject else { return [] }
            let value = node.value(forKey: "accessibilityValue") as? String
            return [value].compactMap { $0 }.filter { !$0.isEmpty }
                + (node.value(forKey: "accessibilityChildren") as? [Any] ?? []).flatMap(values)
        }

        let (warningWindow, warningHost) = show(barRow(used: 85).frame(width: PanelMetrics.width - 2 * PanelMetrics.margin))
        defer { warningWindow.close() }
        try await waitUntil { values(in: warningHost).contains { $0.contains("running out") } }
        XCTAssertTrue(values(in: warningHost).contains { $0.contains("running out") }, "a warning bar must carry the state its colour carries")

        let (healthyWindow, healthyHost) = show(barRow(used: 49, elapsed: 0.5).frame(width: PanelMetrics.width - 2 * PanelMetrics.margin))
        defer { healthyWindow.close() }
        healthyHost.layoutSubtreeIfNeeded()
        XCTAssertFalse(
            values(in: healthyHost).contains { value in ["running out", "critically low", "used up"].contains { value.contains($0) } },
            "a healthy bar states no problem"
        )

        let (usedUpWindow, usedUpHost) = show(barRow(used: 100).frame(width: PanelMetrics.width - 2 * PanelMetrics.margin))
        defer { usedUpWindow.close() }
        try await waitUntil { values(in: usedUpHost).contains { $0.contains("used up") } }
        XCTAssertFalse(values(in: usedUpHost).contains { $0.contains("running out") }, "a used-up bar says the plainer thing")
    }

    func testTheResetsPopoverStaysOpenWhenARefreshChangesTheExpiries() async throws {
        let provider = Provider(id: "claude", kind: .claude)
        var data = WidgetData(title: "Limit Resets", kind: .count, used: 2, limit: nil)
        data.showsResetExpiries = true
        data.values = [MetricValue(number: 2, kind: .count, label: "available")]
        data.expiriesAt = [Date().addingTimeInterval(86_400), Date().addingTimeInterval(7 * 86_400)]
        let descriptor = WidgetDescriptor(provider: provider, key: "resets", metricLabel: data.title, sample: data)
        let live = LiveLine(DashboardLine(descriptor: descriptor, data: data))
        let view = ResetRow(live: live).frame(width: PanelMetrics.width - 2 * PanelMetrics.margin).animationReduction(true)
        let (window, host) = show(view)
        let shown = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        func detail() -> NSWindow? { NSApp.windows.first { $0.isVisible && !shown.contains(ObjectIdentifier($0)) } }
        defer {
            HoverPopoverState.dismissAll()
            ReducedMotionPopoverController.dismissAll()
        }

        try hover(CGPoint(x: host.bounds.maxX - 12, y: host.bounds.midY), window, host)
        try await waitUntil { detail() != nil }
        let opened = try XCTUnwrap(detail())
        let oldHeight = opened.frame.height
        data.expiriesAt.removeFirst()
        data.values = [MetricValue(number: 1, kind: .count, label: "available")]
        live.line = DashboardLine(descriptor: descriptor, data: data)
        try await waitUntil { opened.frame.height < oldHeight }
        XCTAssertTrue(opened.isVisible, "A refresh after a claim dismissed the reset list")
    }
}

@MainActor @Observable private final class LiveLine {
    var line: DashboardLine
    init(_ line: DashboardLine) { self.line = line }
}

private struct ResetRow: View {
    let live: LiveLine
    var body: some View { DashboardLiveRow(line: live.line) }
}
