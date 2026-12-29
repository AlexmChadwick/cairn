import XCTest
@testable import Cairn

final class CodexSparkEntryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func lines(additional: String) throws -> [MetricLine] {
        let body = #"{"rate_limit":{"primary_window":{"used_percent":10,"limit_window_seconds":18000}},"additional_rate_limits":\#(additional)}"#
        let response = HTTPResponse(statusCode: 200, headers: [:], body: Data(body.utf8))
        return try CodexUsageMapper.mapUsageResponse(response, now: now).lines
    }

    private func spark(_ lines: [MetricLine]) -> [(label: String, used: Double)] {
        lines.compactMap { line in
            guard case .progress(let label, let used, _, _, _, _) = line, label.hasPrefix("Spark") else { return nil }
            return (label, used)
        }
    }

    /// Before the fix the first spark-named entry was kept even without a window, so the later entry with
    /// the real meter was never read and Spark showed nothing.
    func testAWindowlessSparkEntryDoesNotHideALaterOneWithAWindow() throws {
        let entries = """
        [{"limit_name":"GPT-5.3-Codex-Spark","rate_limit":{}},
         {"metered_feature":"codex_bengalfox_spark","rate_limit":{"primary_window":{"used_percent":42,"limit_window_seconds":18000},
          "secondary_window":{"used_percent":7,"limit_window_seconds":604800}}}]
        """
        let found = spark(try lines(additional: entries))
        XCTAssertEqual(found.map(\.label), ["Spark", "Spark Weekly"])
        XCTAssertEqual(found.map(\.used), [42, 7])
    }

    func testEveryKindOfEmptySparkEntryIsSkipped() throws {
        let window = #"{"primary_window":{"used_percent":15,"limit_window_seconds":18000}}"#
        for empty in [
            #"{"limit_name":"spark"}"#,
            #"{"limit_name":"spark","rate_limit":null}"#,
            #"{"limit_name":"spark","rate_limit":[]}"#,
            #"{"limit_name":"spark","rate_limit":{"primary_window":null,"secondary_window":null}}"#,
            #"{"limit_name":"spark","rate_limit":{"primary_window":"none"}}"#,
            #"{"limit_name":"spark","rate_limit":{"primary_window":3,"secondary_window":[]}}"#
        ] {
            let found = spark(try lines(additional: "[\(empty),{\"limit_name\":\"Spark\",\"rate_limit\":\(window)}]"))
            XCTAssertEqual(found.map(\.used), [15], empty)
        }
    }

    func testNoSparkMeterWhenNoSparkEntryHasAWindow() throws {
        XCTAssertTrue(spark(try lines(additional: #"[{"limit_name":"spark","rate_limit":{}}]"#)).isEmpty)
        XCTAssertTrue(spark(try lines(additional: "[]")).isEmpty)
        XCTAssertTrue(spark(try lines(additional: #"[1,"spark",null,{"limit_name":"other","rate_limit":{"primary_window":{"used_percent":5}}}]"#)).isEmpty)
        XCTAssertTrue(spark(try lines(additional: #"{"limit_name":"spark"}"#)).isEmpty, "a non-array value is ignored")
    }

    func testTheFirstSparkEntryWithAWindowWinsAndNameMatchIsCaseInsensitive() throws {
        let entries = """
        [{"limit_name":"SPARK Preview","rate_limit":{"primary_window":{"used_percent":20,"limit_window_seconds":18000}}},
         {"limit_name":"spark","rate_limit":{"primary_window":{"used_percent":90,"limit_window_seconds":18000}}}]
        """
        XCTAssertEqual(spark(try lines(additional: entries)).map(\.used), [20])
    }
}
