import CoreGraphics
import SwiftUI
import XCTest
@testable import CairnMobile

final class OcclusionInsetsTests: XCTestCase {
    func testATrailingCameraAddsTrailingPaddingBeyondTheSafeArea() {
        let padding = OcclusionInsets.extraPadding(
            viewSize: CGSize(width: 466, height: 678),
            safeArea: EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0),
            regions: [
                OcclusionInsets.Region(
                    frame: CGRect(x: 390, y: 0, width: 76, height: 40),
                    margins: EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 0),
                    isActive: true
                )
            ]
        )
        XCTAssertGreaterThan(padding.trailing, 70)
        XCTAssertEqual(padding.leading, 0)
        XCTAssertEqual(padding.top, max(0, 48 - 20))
        XCTAssertEqual(padding.bottom, 0)
    }

    func testAnInactiveRegionAddsNoPadding() {
        let padding = OcclusionInsets.extraPadding(
            viewSize: CGSize(width: 466, height: 678),
            safeArea: EdgeInsets(),
            regions: [
                OcclusionInsets.Region(
                    frame: CGRect(x: 390, y: 0, width: 76, height: 40),
                    margins: EdgeInsets(),
                    isActive: false
                )
            ]
        )
        XCTAssertEqual(padding.trailing, 0)
        XCTAssertEqual(padding.top, 0)
    }

    func testTheSplitDetailTitleIsTheMacNameOrEmpty() {
        XCTAssertEqual(DashboardTitle.detail(deviceName: "Alex’s MacBook Pro"), "Alex’s MacBook Pro")
        XCTAssertEqual(DashboardTitle.detail(deviceName: nil), "")
    }
}
