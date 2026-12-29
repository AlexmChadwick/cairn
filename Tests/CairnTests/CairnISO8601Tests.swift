import Foundation
import Testing
@testable import Cairn

struct CairnISO8601Tests {
    @Test func normalizesMicrosecondsWithoutTimezoneLikeClaudeAPI() {
        let date = CairnISO8601.date(from: "2099-01-01T00:00:00.123456")
        #expect(date != nil)
        #expect(CairnISO8601.string(from: date!) == "2099-01-01T00:00:00.123Z")
    }

    @Test func normalizesSpaceSeparatedUTC() {
        let date = CairnISO8601.date(from: "2099-01-01 00:00:00 UTC")
        #expect(date != nil)
    }

    @Test func rejectsImpossibleCalendarDaysInsteadOfRollingThem() {
        #expect(CairnISO8601.date(from: "2026-02-31T00:00:00Z") == nil)
        #expect(CairnISO8601.date(from: "2026-04-31T12:00:00Z") == nil)
        #expect(CairnISO8601.date(from: "2026-02-29T00:00:00.123Z") == nil)
        #expect(CairnISO8601.date(from: "2024-02-29T00:00:00Z") != nil)
        #expect(CairnISO8601.utcDay(from: "2024-02-29") == CairnISO8601.date(from: "2024-02-29T00:00:00Z"))
        #expect(CairnISO8601.utcDay(from: "2026-02-31") == nil)
        #expect(CairnISO8601.utcDay(from: "2026-11-09") == CairnISO8601.date(from: "2026-11-09T00:00:00Z"))
        // An offset can move the instant onto the previous UTC day. The written day still has to exist.
        #expect(CairnISO8601.date(from: "2026-03-01T00:30:00+02:00") != nil)
    }
}
