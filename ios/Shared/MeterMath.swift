import Foundation

enum MeterSeverity: String, Equatable, Sendable {
    case normal, warning, critical
}

/// A weekly allowance’s track. Used up draws an empty track. The provider icon never fades.
struct EmptyBar: Equatable, Sendable {
    var fraction: Double
    var isEmptyTrack: Bool
    var fadesIcon: Bool
}

enum MeterMath {
    static let dayMs = 86_400_000
    static let useItOrLoseItLead: TimeInterval = 24 * 60 * 60

    static func rounded(_ value: Double, kind: String) -> Double {
        switch kind {
        case "percent": value.rounded()
        case "count": (value * 10).rounded() / 10
        case "dollars": (value * 100).rounded() / 100
        default: value
        }
    }

    static func isSpent(used: Double, limit: Double, kind: String) -> Bool {
        guard limit > 0, used.isFinite, limit.isFinite else { return false }
        return rounded(limit - used, kind: kind) <= 0
    }

    static func isWeekly(title: String, periodMs: Int?) -> Bool {
        if title.localizedCaseInsensitiveContains("weekly") { return true }
        if let periodMs, (6...8).contains(periodMs / dayMs) { return true }
        return false
    }

    static func remainingFraction(used: Double, limit: Double) -> Double {
        guard limit > 0, limit.isFinite, used.isFinite else { return 0 }
        return min(max((limit - used) / limit, 0), 1)
    }

    static func drawFraction(used: Double, limit: Double, showUsed: Bool) -> Double {
        guard limit > 0, limit.isFinite, used.isFinite else { return 0 }
        let raw = showUsed ? used / limit : max(limit - used, 0) / limit
        return min(max(raw, 0), 1)
    }

    static func severity(used: Double, limit: Double?, warning: Int, critical: Int) -> MeterSeverity {
        guard let limit, limit > 0, limit.isFinite, used.isFinite else { return .normal }
        let percentLeft = Int((remainingFraction(used: used, limit: limit) * 100).rounded())
        if percentLeft <= critical { return .critical }
        return percentLeft <= warning ? .warning : .normal
    }

    /// Headline meter for a provider row. Nil when the account has no weekly allowance.
    static func weeklyTrack(
        title: String, periodMs: Int?, used: Double, limit: Double?, kind: String, showUsed: Bool
    ) -> EmptyBar? {
        guard isWeekly(title: title, periodMs: periodMs), let limit, limit > 0, limit.isFinite, used.isFinite else { return nil }
        if isSpent(used: used, limit: limit, kind: kind) {
            return EmptyBar(fraction: 0, isEmptyTrack: true, fadesIcon: false)
        }
        return EmptyBar(
            fraction: drawFraction(used: used, limit: limit, showUsed: showUsed),
            isEmptyTrack: false,
            fadesIcon: false
        )
    }

    /// Priority’s used-up ring, and any other used-up limit: an empty track at full strength.
    static func usedUpRing(fraction: Double, isUsedUp: Bool) -> EmptyBar {
        if isUsedUp { return EmptyBar(fraction: 0, isEmptyTrack: true, fadesIcon: false) }
        guard fraction.isFinite else { return EmptyBar(fraction: 0, isEmptyTrack: false, fadesIcon: false) }
        return EmptyBar(fraction: min(max(fraction, 0), 1), isEmptyTrack: false, fadesIcon: false)
    }

    static func isFreshSession(_ line: SnapshotDocument.Line, now: Date) -> Bool {
        guard line.limit != nil, line.used <= 0 else { return false }
        switch line.sessionStart {
        case "zeroUsage":
            guard let resetsAt = line.resetsAt else { return false }
            return now < resetsAt
        case "missingResetDate":
            return line.resetsAt == nil
        default:
            return false
        }
    }

    static func elapsedShare(resetsAt: Date, period: TimeInterval, now: Date) -> Double? {
        guard period > 0 else { return nil }
        let elapsed = now.timeIntervalSince(resetsAt.addingTimeInterval(-period))
        guard elapsed >= max(60, period * 0.01), now < resetsAt else { return nil }
        return elapsed / period
    }

    struct PaceResult: Equatable {
        enum Status: Equatable { case ahead, onTrack, behind }
        var status: Status
        var projectedFraction: Double
    }

    static func pace(used: Double, limit: Double, resetsAt: Date, period: TimeInterval, now: Date) -> PaceResult? {
        guard limit > 0, used > 0, let share = elapsedShare(resetsAt: resetsAt, period: period, now: now), share > 0 else {
            return nil
        }
        let projected = used / share
        let projectedFraction = projected / limit
        if used >= limit { return PaceResult(status: .behind, projectedFraction: projectedFraction) }
        let status: PaceResult.Status
        if projected <= limit * 0.9 { status = .ahead }
        else if projected <= limit { status = .onTrack }
        else { status = .behind }
        return PaceResult(status: status, projectedFraction: projectedFraction)
    }

    enum MeterState: Equatable { case spent, runningOut, closeToLimit, healthy, unpaced }

    static func meterState(
        used: Double, limit: Double?, kind: String, resetsAt: Date?, periodMs: Int?, fresh: Bool, now: Date
    ) -> MeterState {
        guard let limit, limit > 0 else { return .unpaced }
        if isSpent(used: used, limit: limit, kind: kind) { return .spent }
        guard !fresh, let resetsAt, let periodMs, periodMs > 0,
              let pace = pace(used: used, limit: limit, resetsAt: resetsAt, period: TimeInterval(periodMs) / 1000, now: now)
        else { return .unpaced }
        switch pace.status {
        case .ahead: return .healthy
        case .onTrack:
            let spare = Int(((1 - pace.projectedFraction) * 100).rounded())
            return spare >= 1 ? .closeToLimit : .runningOut
        case .behind: return .runningOut
        }
    }

    /// Spoken pace relative to the allowance: "ahead of pace" means usage is projected to run out early.
    static func pacePhrase(
        used: Double, limit: Double?, resetsAt: Date?, periodMs: Int?, fresh: Bool, now: Date
    ) -> String? {
        guard let limit, limit > 0, !fresh, let resetsAt, let periodMs, periodMs > 0,
              let result = pace(used: used, limit: limit, resetsAt: resetsAt, period: TimeInterval(periodMs) / 1000, now: now)
        else { return nil }
        switch result.status {
        case .ahead: return "behind pace"
        case .onTrack: return "on pace"
        case .behind: return "ahead of pace"
        }
    }

    static func paceMark(
        used: Double, limit: Double?, kind: String, resetsAt: Date?, periodMs: Int?,
        showUsed: Bool, enabled: Bool, fresh: Bool, now: Date
    ) -> Double? {
        guard enabled, let limit, limit > 0, !isSpent(used: used, limit: limit, kind: kind), !fresh,
              let resetsAt, let periodMs, periodMs > 0,
              let share = elapsedShare(resetsAt: resetsAt, period: TimeInterval(periodMs) / 1000, now: now)
        else { return nil }
        return showUsed ? share : 1 - share
    }

    static func runway(used: Double, limit: Double, resetsAt: Date, period: TimeInterval, fresh: Bool, now: Date) -> TimeInterval? {
        guard !fresh, let pace = pace(used: used, limit: limit, resetsAt: resetsAt, period: period, now: now),
              pace.projectedFraction > 0
        else { return nil }
        return max(0, 1 - used / limit) * period / pace.projectedFraction
    }

    static func isUnusedNearReset(_ line: SnapshotDocument.Line, now: Date) -> Bool {
        guard line.kind != "dollars", let limit = line.limit, limit > 0,
              let resetsAt = line.resetsAt, let periodMs = line.periodDurationMs, periodMs > dayMs
        else { return false }
        let untilReset = resetsAt.timeIntervalSince(now)
        let percentLeft = Int((remainingFraction(used: line.used, limit: limit) * 100).rounded())
        return untilReset > 0 && untilReset <= useItOrLoseItLead && percentLeft > 50
    }
}
