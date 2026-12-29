import Foundation

struct WeeklyHeadline: Equatable, Sendable {
    var percentText: String?
    var track: EmptyBar
    var accessibility: String
}

struct PhoneRow: Identifiable, Equatable, Sendable {
    var id: String
    var providerKind: String
    var providerName: String
    var accountLabel: String?
    var title: String
    var amount: String
    var reset: String?
    var callout: String?
    var severity: MeterSeverity
    var paceMark: Double?
    var track: EmptyBar
    var isBounded: Bool
    var accessibility: String
}

struct PhoneNotice: Identifiable, Equatable, Sendable {
    var id: String
    var providerKind: String
    var providerName: String
    var accountLabel: String?
    var message: String
}

struct PhoneBoard: Equatable, Sendable {
    var pinned: [PhoneRow]
    var runningOut: [PhoneRow]
    var useItOrLoseIt: [PhoneRow]
    var usedUp: [PhoneRow]
    var notices: [PhoneNotice]
    var waiting: [PhoneNotice]
    var showsClear: Bool
    var hasReportedLimits: Bool

    /// The Bars icon, top to bottom: pinned, running out, use it or lose it, then used up. At most five.
    var menuBars: [PhoneRow] {
        Array((pinned + runningOut + useItOrLoseIt + usedUp).filter(\.isBounded).prefix(BarGeometry.maxBars))
    }
}

struct UsageMeter: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var amount: String
    var reset: String?
    var severity: MeterSeverity
    var fraction: Double
    var paceMark: Double?
    var isEmptyTrack: Bool
    var accessibility: String
}

struct UsageFigure: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var text: String
}

struct UsageCard: Identifiable, Equatable, Sendable {
    var id: String
    var providerKind: String
    var providerName: String
    var accountLabel: String?
    var plan: String?
    var weekly: WeeklyHeadline?
    var meters: [UsageMeter]
    var figures: [UsageFigure]
    var problem: String?
    var isWaiting: Bool
}

struct BarSlot: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var providerName: String
    var fraction: Double
    var isEmptyTrack: Bool
    /// Whether `fraction` counts what is used (true) or what is left (false), for speech.
    var showsUsed: Bool = true

    var accessibility: String {
        SpokenUsage.bar(
            providerName: providerName, title: title, fraction: fraction,
            isEmptyTrack: isEmptyTrack, showsUsed: showsUsed
        )
    }
}

enum PhoneModels {
    static func board(_ snapshot: SnapshotDocument, now: Date) -> PhoneBoard {
        let display = snapshot.display
        var indexed: [(Int, Ranked)] = []
        var notices: [PhoneNotice] = []
        var waiting: [PhoneNotice] = []
        var bounded = false
        var order = 0
        for family in snapshot.families {
            for account in family.accounts {
                if let problem = account.problem?.nilIfBlank {
                    notices.append(PhoneNotice(
                        id: account.id, providerKind: family.kind, providerName: family.name,
                        accountLabel: account.label, message: problem
                    ))
                } else if account.isWaiting {
                    waiting.append(PhoneNotice(
                        id: account.id, providerKind: family.kind, providerName: family.name,
                        accountLabel: account.label, message: "Waiting for Usage"
                    ))
                }
                for line in account.lines {
                    if line.isBounded { bounded = true }
                    if let ranked = rank(line, family: family, account: account, display: display, now: now, order: order) {
                        indexed.append((order, ranked))
                    }
                    order += 1
                }
            }
        }
        let ranked = indexed.sorted { lhs, rhs in
            if lhs.1.tier != rhs.1.tier { return lhs.1.tier < rhs.1.tier }
            if lhs.1.closeness != rhs.1.closeness { return lhs.1.closeness < rhs.1.closeness }
            return lhs.0 < rhs.0
        }.map(\.1)
        let listed = Set(ranked.map(\.row.id))
        let pinned = pinnedRows(snapshot, listed: listed, now: now)
        let runningOut = ranked.filter { $0.section == .runningOut }.map(\.row)
        return PhoneBoard(
            pinned: pinned,
            runningOut: runningOut,
            useItOrLoseIt: ranked.filter { $0.section == .useItOrLoseIt }.map(\.row),
            usedUp: ranked.filter { $0.section == .usedUp }.map(\.row),
            notices: notices,
            waiting: waiting,
            showsClear: waiting.isEmpty && notices.isEmpty && runningOut.isEmpty && bounded,
            hasReportedLimits: bounded
        )
    }

    static func cards(_ snapshot: SnapshotDocument, now: Date) -> [UsageCard] {
        snapshot.families.flatMap { family in
            family.accounts.map { account in
                card(account, family: family, display: snapshot.display, now: now)
            }
        }
    }

    static func weeklyHeadline(lines: [SnapshotDocument.Line], display: DisplaySettings) -> WeeklyHeadline? {
        let match = lines.first { MeterMath.isWeekly(title: $0.title, periodMs: $0.periodDurationMs) && $0.limit != nil }
            ?? lines.first { MeterMath.isWeekly(title: $0.title, periodMs: $0.periodDurationMs) }
        guard let line = match, let track = MeterMath.weeklyTrack(
            title: line.title, periodMs: line.periodDurationMs, used: line.used, limit: line.limit,
            kind: line.kind, showUsed: display.showsUsed
        ) else { return nil }
        let percent = track.isEmptyTrack ? nil : UsageFormat.percent(track.fraction)
        let spoken = track.isEmptyTrack
            ? "Weekly allowance used up"
            : "Weekly, " + SpokenUsage.amount(percent ?? "", isRemaining: !display.showsUsed)
        return WeeklyHeadline(percentText: percent, track: track, accessibility: spoken)
    }

    static func menuBarSlots(_ snapshot: SnapshotDocument, now: Date) -> [BarSlot] {
        board(snapshot, now: now).menuBars.map {
            BarSlot(id: $0.id, title: $0.title, providerName: $0.providerName, fraction: $0.track.fraction, isEmptyTrack: $0.track.isEmptyTrack,
                    showsUsed: snapshot.display.showsUsed)
        }
    }

    private struct Ranked {
        enum Section { case runningOut, usedUp, useItOrLoseIt }
        var row: PhoneRow
        var section: Section
        var tier: Int
        var closeness: Double
    }

    private static func rank(
        _ line: SnapshotDocument.Line, family: SnapshotDocument.Family, account: SnapshotDocument.Account,
        display: DisplaySettings, now: Date, order: Int
    ) -> Ranked? {
        if line.balance == 0 {
            return Ranked(
                row: row(line, family: family, account: account, display: display, now: now, usedUp: true, callout: nil, amount: line.figures?.first),
                section: .usedUp, tier: 2, closeness: .infinity
            )
        }
        guard let limit = line.limit, limit > 0 else { return nil }
        let fresh = MeterMath.isFreshSession(line, now: now)
        if MeterMath.isSpent(used: line.used, limit: limit, kind: line.kind) {
            return Ranked(
                row: row(line, family: family, account: account, display: display, now: now, usedUp: true, callout: nil, amount: nil),
                section: .usedUp, tier: 2,
                closeness: line.resetsAt?.timeIntervalSinceReferenceDate ?? .infinity
            )
        }
        let severity = MeterMath.severity(used: line.used, limit: limit, warning: display.warning, critical: display.critical)
        if severity != .normal {
            let runway = runway(line, limit: limit, fresh: fresh, now: now)
            return Ranked(
                row: row(line, family: family, account: account, display: display, now: now, usedUp: false, callout: nil, amount: nil),
                section: .runningOut, tier: runway == nil ? 1 : 0, closeness: runway ?? MeterMath.remainingFraction(used: line.used, limit: limit)
            )
        }
        if display.burningFast, line.isBurningFast || burningNow(line, limit: limit, fresh: fresh, now: now),
           let runway = runway(line, limit: limit, fresh: fresh, now: now) {
            let outIn: TimeInterval? = {
                guard let resetsAt = line.resetsAt, runway < resetsAt.timeIntervalSince(now) else { return nil }
                return runway
            }()
            let callout = outIn.flatMap { UsageFormat.compactDuration($0) }.map { "Out in \($0)" }
            let spokenCallout = outIn.flatMap { SpokenUsage.duration($0) }.map { "runs out in \($0)" }
            return Ranked(
                row: row(line, family: family, account: account, display: display, now: now, usedUp: false, callout: callout, amount: nil, spokenCallout: spokenCallout),
                section: .runningOut, tier: 0, closeness: runway
            )
        }
        guard display.useItOrLoseIt, MeterMath.isUnusedNearReset(line, now: now), let resetsAt = line.resetsAt,
              let duration = UsageFormat.compactDuration(resetsAt.timeIntervalSince(now)),
              let spokenDuration = SpokenUsage.duration(resetsAt.timeIntervalSince(now))
        else { return nil }
        return Ranked(
            row: row(line, family: family, account: account, display: display, now: now, usedUp: false, callout: "Resets in \(duration)", amount: nil, spokenCallout: "resets in \(spokenDuration)"),
            section: .useItOrLoseIt, tier: 3, closeness: resetsAt.timeIntervalSinceReferenceDate
        )
    }

    private static func burningNow(_ line: SnapshotDocument.Line, limit: Double, fresh: Bool, now: Date) -> Bool {
        let state = MeterMath.meterState(
            used: line.used, limit: limit, kind: line.kind, resetsAt: line.resetsAt,
            periodMs: line.periodDurationMs, fresh: fresh, now: now
        )
        switch state {
        case .runningOut: return true
        case .closeToLimit: return line.isBurningFast
        case .spent, .healthy, .unpaced: return false
        }
    }

    private static func runway(_ line: SnapshotDocument.Line, limit: Double, fresh: Bool, now: Date) -> TimeInterval? {
        guard let resetsAt = line.resetsAt, let periodMs = line.periodDurationMs, periodMs > 0 else { return nil }
        return MeterMath.runway(
            used: line.used, limit: limit, resetsAt: resetsAt, period: TimeInterval(periodMs) / 1000, fresh: fresh, now: now
        )
    }

    private static func pinnedRows(_ snapshot: SnapshotDocument, listed: Set<String>, now: Date) -> [PhoneRow] {
        snapshot.families.flatMap { family in
            family.accounts.flatMap { account in
                account.lines.compactMap { line -> PhoneRow? in
                    guard line.isPinned, !listed.contains(line.id) else { return nil }
                    return row(line, family: family, account: account, display: snapshot.display, now: now, usedUp: false, callout: nil, amount: nil)
                }
            }
        }
    }

    private static func row(
        _ line: SnapshotDocument.Line, family: SnapshotDocument.Family, account: SnapshotDocument.Account,
        display: DisplaySettings, now: Date, usedUp: Bool, callout: String?, amount override: String?, spokenCallout: String? = nil
    ) -> PhoneRow {
        let fresh = MeterMath.isFreshSession(line, now: now)
        let limit = line.limit
        let showUsed = display.showsUsed
        let fraction = limit.map { MeterMath.drawFraction(used: line.used, limit: $0, showUsed: showUsed) } ?? 0
        let track = MeterMath.usedUpRing(fraction: fraction, isUsedUp: usedUp)
        let severity = usedUp
            ? MeterSeverity.critical
            : MeterMath.severity(used: line.used, limit: limit, warning: display.warning, critical: display.critical)
        let amount = override ?? (showUsed ? line.usedText : (line.leftText ?? line.usedText))
        let reset = fresh ? nil : UsageFormat.reset(at: line.resetsAt, now: now, clock: display.showsClockTimes)
        let pace = track.isEmptyTrack ? nil : MeterMath.paceMark(
            used: line.used, limit: limit, kind: line.kind, resetsAt: line.resetsAt, periodMs: line.periodDurationMs,
            showUsed: showUsed, enabled: display.paceMarks, fresh: fresh, now: now
        )
        let name = [family.name.nilIfBlank, account.label?.nilIfBlank].compactMap { $0 }.joined(separator: ", ")
        let spokenClock: String? = fresh ? nil : SpokenUsage.reset(at: line.resetsAt, now: now, clock: display.showsClockTimes)
        let spokenReset: String = spokenCallout ?? callout ?? spokenClock ?? ""
        let spokenTrack = track.isEmptyTrack
            ? "used up"
            : (override == nil ? SpokenUsage.amount(amount, isRemaining: !showUsed && line.leftText != nil) : amount)
        let spokenPace = MeterMath.pacePhrase(
            used: line.used, limit: limit, resetsAt: line.resetsAt, periodMs: line.periodDurationMs,
            fresh: fresh, now: now
        )
        let spoken = [name, line.title, spokenTrack, spokenReset, spokenPace].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return PhoneRow(
            id: line.id, providerKind: family.kind, providerName: family.name, accountLabel: account.label,
            title: line.title, amount: amount, reset: usedUp ? reset : (callout == nil ? reset : nil),
            callout: callout, severity: severity, paceMark: pace, track: track, isBounded: line.isBounded,
            accessibility: spoken
        )
    }

    private static func card(
        _ account: SnapshotDocument.Account, family: SnapshotDocument.Family, display: DisplaySettings, now: Date
    ) -> UsageCard {
        var meters: [UsageMeter] = []
        var figures: [UsageFigure] = []
        for line in account.lines {
            let fresh = MeterMath.isFreshSession(line, now: now)
            if let limit = line.limit, limit > 0 {
                let weeklySpent = MeterMath.isWeekly(title: line.title, periodMs: line.periodDurationMs)
                    && MeterMath.isSpent(used: line.used, limit: limit, kind: line.kind)
                let fraction = weeklySpent ? 0 : MeterMath.drawFraction(used: line.used, limit: limit, showUsed: display.showsUsed)
                let amount = display.showsUsed ? line.usedText : (line.leftText ?? line.usedText)
                let reset = fresh ? nil : UsageFormat.reset(at: line.resetsAt, now: now, clock: display.showsClockTimes)
                let pace = weeklySpent ? nil : MeterMath.paceMark(
                    used: line.used, limit: limit, kind: line.kind, resetsAt: line.resetsAt, periodMs: line.periodDurationMs,
                    showUsed: display.showsUsed, enabled: display.paceMarks, fresh: fresh, now: now
                )
                let severity = MeterMath.severity(used: line.used, limit: limit, warning: display.warning, critical: display.critical)
                let spokenPace = MeterMath.pacePhrase(
                    used: line.used, limit: limit, resetsAt: line.resetsAt, periodMs: line.periodDurationMs,
                    fresh: fresh, now: now
                )
                let spokenAmount = SpokenUsage.amount(amount, isRemaining: !display.showsUsed && line.leftText != nil)
                let spokenReset = fresh ? nil : SpokenUsage.reset(at: line.resetsAt, now: now, clock: display.showsClockTimes)
                let spoken = weeklySpent
                    ? "\(line.title), used up"
                    : [line.title, spokenAmount, spokenReset, spokenPace].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
                meters.append(UsageMeter(
                    id: line.id, title: line.title, amount: amount, reset: reset, severity: severity,
                    fraction: fraction, paceMark: pace, isEmptyTrack: weeklySpent, accessibility: spoken
                ))
            } else {
                let text = line.figures?.joined(separator: " · ") ?? line.usedText
                figures.append(UsageFigure(id: line.id, title: line.title, text: text))
            }
        }
        return UsageCard(
            id: account.id, providerKind: family.kind, providerName: family.name, accountLabel: account.label,
            plan: account.plan, weekly: weeklyHeadline(lines: account.lines, display: display),
            meters: meters, figures: figures, problem: account.problem, isWaiting: account.isWaiting
        )
    }
}

extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Optional where Wrapped == String {
    var nilIfBlank: String? { self?.nilIfBlank }
}
