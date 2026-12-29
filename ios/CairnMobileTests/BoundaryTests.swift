import XCTest
@testable import CairnMobile

final class BoundaryTests: XCTestCase {
    // MARK: - MeterMath Boundaries

    func testRemainingFractionClampsAndHandlesNonFiniteNumbers() {
        // Normal bounds
        XCTAssertEqual(MeterMath.remainingFraction(used: 0, limit: 100), 1.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: 50, limit: 100), 0.5)
        XCTAssertEqual(MeterMath.remainingFraction(used: 100, limit: 100), 0.0)

        // Exceeding bounds
        XCTAssertEqual(MeterMath.remainingFraction(used: 150, limit: 100), 0.0, "Used > limit clamps to 0")
        XCTAssertEqual(MeterMath.remainingFraction(used: -25, limit: 100), 1.0, "Negative used clamps to 1")

        // Non-finite and zero boundaries
        XCTAssertEqual(MeterMath.remainingFraction(used: .nan, limit: 100), 0.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: 50, limit: .nan), 0.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: .infinity, limit: 100), 0.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: 50, limit: .infinity), 0.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: 50, limit: 0), 0.0)
        XCTAssertEqual(MeterMath.remainingFraction(used: 50, limit: -100), 0.0)
    }

    func testDrawFractionClampsAndHandlesNonFiniteNumbers() {
        // Show used: true
        XCTAssertEqual(MeterMath.drawFraction(used: 0, limit: 100, showUsed: true), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 100, limit: 100, showUsed: true), 1.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 150, limit: 100, showUsed: true), 1.0)
        XCTAssertEqual(MeterMath.drawFraction(used: -10, limit: 100, showUsed: true), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: .nan, limit: 100, showUsed: true), 0.0)

        // Show used: false (remaining)
        XCTAssertEqual(MeterMath.drawFraction(used: 0, limit: 100, showUsed: false), 1.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 100, limit: 100, showUsed: false), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 150, limit: 100, showUsed: false), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: -10, limit: 100, showUsed: false), 1.0)
        XCTAssertEqual(MeterMath.drawFraction(used: .nan, limit: 100, showUsed: false), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 50, limit: .nan, showUsed: false), 0.0)
        XCTAssertEqual(MeterMath.drawFraction(used: 50, limit: 0, showUsed: false), 0.0)
    }

    func testSeverityBoundariesAndNonFiniteGuard() {
        // Warning: 30%, Critical: 10%
        XCTAssertEqual(MeterMath.severity(used: 95, limit: 100, warning: 30, critical: 10), .critical)
        XCTAssertEqual(MeterMath.severity(used: 90, limit: 100, warning: 30, critical: 10), .critical)
        XCTAssertEqual(MeterMath.severity(used: 89, limit: 100, warning: 30, critical: 10), .warning)
        XCTAssertEqual(MeterMath.severity(used: 70, limit: 100, warning: 30, critical: 10), .warning)
        XCTAssertEqual(MeterMath.severity(used: 69, limit: 100, warning: 30, critical: 10), .normal)
        XCTAssertEqual(MeterMath.severity(used: 0, limit: 100, warning: 30, critical: 10), .normal)

        // Over 100% used is critical
        XCTAssertEqual(MeterMath.severity(used: 120, limit: 100, warning: 30, critical: 10), .critical)

        // Non-finite guards should not crash
        XCTAssertEqual(MeterMath.severity(used: .nan, limit: 100, warning: 30, critical: 10), .normal)
        XCTAssertEqual(MeterMath.severity(used: 50, limit: .nan, warning: 30, critical: 10), .normal)
        XCTAssertEqual(MeterMath.severity(used: 50, limit: nil, warning: 30, critical: 10), .normal)
    }

    func testUsedUpRingFractionHandling() {
        XCTAssertEqual(MeterMath.usedUpRing(fraction: 1.0, isUsedUp: true), EmptyBar(fraction: 0, isEmptyTrack: true, fadesIcon: false))
        XCTAssertEqual(MeterMath.usedUpRing(fraction: .nan, isUsedUp: false), EmptyBar(fraction: 0, isEmptyTrack: false, fadesIcon: false))
        XCTAssertEqual(MeterMath.usedUpRing(fraction: -0.5, isUsedUp: false), EmptyBar(fraction: 0, isEmptyTrack: false, fadesIcon: false))
        XCTAssertEqual(MeterMath.usedUpRing(fraction: 1.5, isUsedUp: false), EmptyBar(fraction: 1, isEmptyTrack: false, fadesIcon: false))
    }

    // MARK: - BarGeometry Boundaries

    func testFillOnZeroOrNegativeTrackWidth() {
        let zero = BarGeometry.fill(trackW: 0, fraction: 0.5)
        XCTAssertEqual(zero.fillW, 0)
        XCTAssertEqual(zero.remainderW, 0)
        XCTAssertNil(zero.dividerX)

        let negative = BarGeometry.fill(trackW: -50, fraction: 0.5)
        XCTAssertEqual(negative.fillW, 0)
        XCTAssertEqual(negative.remainderW, 0)
        XCTAssertNil(negative.dividerX)

        let nanWidth = BarGeometry.fill(trackW: .nan, fraction: 0.5)
        XCTAssertEqual(nanWidth.fillW, 0)
        XCTAssertEqual(nanWidth.remainderW, 0)
        XCTAssertNil(nanWidth.dividerX)

        for quantizeTail in [false, true] {
            let narrow = BarGeometry.fill(trackW: 0.5, fraction: 0.5, quantizeTail: quantizeTail)
            XCTAssertEqual(narrow.fillW, 0.5)
            XCTAssertEqual(narrow.remainderW, 0)
            XCTAssertNil(narrow.dividerX)
        }

        let nanFraction = BarGeometry.fill(trackW: 100, fraction: .nan)
        XCTAssertEqual(nanFraction.fillW, 0)
        XCTAssertEqual(nanFraction.remainderW, 0)
    }

    func testFillOverHundredPercent() {
        let overRow = BarGeometry.fill(trackW: 100, fraction: 1.5, quantizeTail: false)
        XCTAssertEqual(overRow.fillW, 100)
        XCTAssertEqual(overRow.remainderW, 0)
        XCTAssertNil(overRow.dividerX)

        let overCompact = BarGeometry.fill(trackW: 100, fraction: 1.5, quantizeTail: true)
        XCTAssertEqual(overCompact.fillW, 100)
        XCTAssertEqual(overCompact.remainderW, 0)
        XCTAssertNil(overCompact.dividerX)
    }

    // MARK: - UsageFormat Boundaries

    func testPercentFormattingBoundaries() {
        XCTAssertEqual(UsageFormat.percent(0), "0%")
        XCTAssertEqual(UsageFormat.percent(0.50), "50%")
        XCTAssertEqual(UsageFormat.percent(1.0), "100%")
        XCTAssertEqual(UsageFormat.percent(1.25), "100%", "Over 100% clamps to 100%")
        XCTAssertEqual(UsageFormat.percent(-0.25), "0%", "Negative clamps to 0%")
        XCTAssertEqual(UsageFormat.percent(.nan), "0%", "NaN safely returns 0% without crashing")
        XCTAssertEqual(UsageFormat.percent(.infinity), "0%", "Infinity safely returns 0% without crashing")
    }

    func testTokensFormattingBoundaries() {
        XCTAssertEqual(UsageFormat.tokens(0), "0")
        XCTAssertEqual(UsageFormat.tokens(750), "750")
        XCTAssertEqual(UsageFormat.tokens(1_500_000), "1.5M")
        XCTAssertEqual(UsageFormat.tokens(2_500_000_000), "2.5B")
        XCTAssertEqual(UsageFormat.tokens(.nan), "0")
        XCTAssertEqual(UsageFormat.tokens(.infinity), "0")
        XCTAssertEqual(UsageFormat.tokens(-100), "0")
    }

    func testDollarsFormattingBoundaries() {
        XCTAssertEqual(UsageFormat.dollars(12.34), "$" + 12.34.formatted(.number.precision(.fractionLength(2))))
        XCTAssertEqual(UsageFormat.dollars(-1_250), "$" + (-1_250.0).formatted(.number.precision(.fractionLength(0))))
        XCTAssertEqual(UsageFormat.dollars(.nan), "$0.00")
        XCTAssertEqual(UsageFormat.dollars(.infinity), "$0.00")
    }

    func testCompactDurationBoundaries() {
        XCTAssertNil(UsageFormat.compactDuration(0))
        XCTAssertNil(UsageFormat.compactDuration(-10))
        XCTAssertNil(UsageFormat.compactDuration(.nan))
        XCTAssertNil(UsageFormat.compactDuration(.infinity))
        XCTAssertNil(UsageFormat.compactDuration(1e15), "Excessively large duration should not overflow Int")

        XCTAssertEqual(UsageFormat.compactDuration(45), "1m")
        XCTAssertEqual(UsageFormat.compactDuration(120), "2m")
        XCTAssertEqual(UsageFormat.compactDuration(3_660), "1h 1m")
        XCTAssertEqual(UsageFormat.compactDuration(7_200), "2h")
        XCTAssertEqual(UsageFormat.compactDuration(90_000), "1d 1h")
        XCTAssertEqual(UsageFormat.compactDuration(172_800), "2d", "a zero second unit is left out, as on the Mac")
        XCTAssertEqual(UsageFormat.compactDuration(172_800 + 3_600), "2d 1h")
    }

    // MARK: - Contrast Boundaries

    func testContrastCalculationsHandleNonFiniteChannels() {
        let nanColor = SRGB(r: .nan, g: 0.5, b: 0.5)
        let white = SRGB(r: 1, g: 1, b: 1)
        let ratio = ContrastRatio.ratio(nanColor, on: white)
        XCTAssertTrue(ratio.isFinite)
        XCTAssertGreaterThanOrEqual(ratio, 1.0)
        XCTAssertLessThanOrEqual(ratio, 21.0)

        let mixed = MarkContrast.mix(nanColor, onto: white, amount: .nan)
        XCTAssertTrue(mixed.r.isFinite)
        XCTAssertTrue(mixed.g.isFinite)
        XCTAssertTrue(mixed.b.isFinite)
    }
}
