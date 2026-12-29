import XCTest
@testable import Cairn

final class GrokUsageMapperTests: XCTestCase {
    func testA412OtherThanTheTeamPrincipalsRefusalIsARequestFailure() throws {
        let other = HTTPResponse(statusCode: 412, headers: [:], body: Data(#"{"error":"precondition failed"}"#.utf8))
        XCTAssertThrowsError(try GrokUsageMapper.mapCreditsConfig(other)) { error in
            XCTAssertEqual(error as? ProviderError, .requestFailed(412))
        }
    }

    func testAPayAsYouGoCapTooLargeForAnIntIsAnInvalidResponse() {
        let body = #"""
        {"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-06-30T21:36:52Z",
         "end":"2026-07-07T21:36:52Z"},"onDemandCap":{"val":1e300}}}
        """#
        XCTAssertThrowsError(try GrokUsageMapper.mapCreditsConfig(HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8)))) { error in
            XCTAssertEqual(error as? ProviderError, .invalidResponse)
        }
    }

    func testANonWeeklyPeriodWithNoCapStillShowsItsUsage() throws {
        let body = #"""
        {"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","start":"2026-07-01T00:00:00Z",
         "end":"2026-08-01T00:00:00Z"},"creditUsagePercent":42}}
        """#
        let mapped = try GrokUsageMapper.mapCreditsConfig(HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8)))
        XCTAssertEqual(mapped.lines.count, 1)
        guard case .progress("Monthly limit", let used, 100, .percent, let resetsAt, _)? = mapped.lines.first else {
            return XCTFail("expected a Monthly limit meter, got \(mapped.lines)")
        }
        XCTAssertEqual(used, 42)
        XCTAssertEqual(resetsAt, CairnISO8601.date(from: "2026-08-01T00:00:00Z"))
    }

    func testAPeriodTypeWithoutTheUsualPrefixIsAUsageLimit() throws {
        let body = #"""
        {"config":{"currentPeriod":{"type":"rolling","start":"2026-07-01T00:00:00Z","end":"2026-07-02T00:00:00Z"}}}
        """#
        let mapped = try GrokUsageMapper.mapCreditsConfig(HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8)))
        XCTAssertEqual(mapped.lines.map(\.label), ["Usage limit"])
    }
}
