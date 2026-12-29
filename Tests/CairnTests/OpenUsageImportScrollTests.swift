import AppKit
import SwiftUI
import XCTest
@testable import Cairn

/// The import sheet's scroll sizes to its rows, and when they overflow it ends between two rows.
@MainActor
final class OpenUsageImportScrollTests: QuietWindowTestCase {
    private func height(rows: Int, maxHeight: CGFloat) async throws -> CGFloat {
        let scroll = OpenUsageImportScroll(maxHeight: maxHeight) {
            VStack(spacing: 10) {
                ForEach(0..<rows, id: \.self) { _ in
                    Color.clear.frame(height: 30).importScrollStop()
                }
            }
        }
        let (window, host) = show(scroll, in: .borderless, size: CGSize(width: 200, height: 600))
        defer { window.close() }
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        return host.fittingSize.height
    }

    func testTakesTheContentsHeightWhenItFits() async throws {
        let fitting = try await height(rows: 3, maxHeight: 400)
        XCTAssertEqual(fitting, 110, accuracy: 0.5, "three 30-point rows and two 10-point gaps")
    }

    func testAnOverflowingListEndsBetweenRows() async throws {
        // Rows end at 30, 70, and 110: 110 is past the cap, so the list ends 5 points below 70.
        let fitting = try await height(rows: 10, maxHeight: 100)
        XCTAssertEqual(fitting, 75, accuracy: 0.5, "the visible area ends in the gap, not inside the third row")
    }

    func testTheCapKeepsTheReserveOnEveryScreen() {
        typealias Scroll = OpenUsageImportScroll<EmptyView>
        XCTAssertEqual(Scroll.cap(visibleHeight: 1_000), 810, "a tall screen gives the list all that is left")
        XCTAssertEqual(Scroll.cap(visibleHeight: 400), 210, "a small screen is not stretched to a fixed minimum")
        XCTAssertEqual(Scroll.cap(visibleHeight: 100), 0, "a screen shorter than the reserve never goes negative")
        for visible in stride(from: CGFloat(100), through: 2_000, by: 50) {
            XCTAssertLessThanOrEqual(Scroll.cap(visibleHeight: visible) + 190, max(visible, 190), "the header and buttons still fit at \(visible)")
        }
    }
}
