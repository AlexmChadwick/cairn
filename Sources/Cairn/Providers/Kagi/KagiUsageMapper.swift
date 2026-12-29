import Foundation

/// Kagi's billing page, mapped to meter lines. Kagi has no usage API (it declined a read-only
/// consumption API request in June 2025), so the parse reads the HTML a signed-in browser sees.
/// It is label-driven and case-insensitive, and every label set below can be widened when another
/// locale shows up; the documented locales are English and Norwegian.
///
/// Checked against public docs, kagi-cli, and the gnome usage extension, and against the
/// signed-out redirect observed without a session on 9 November 2026. Still unverified on a
/// live signed-in page: the exact DOM of each plan, whether Professional prints a searches
/// summary or only the daily table, and the AI pool versus the plan's list price.
enum KagiUsageMapper {
    static let searchesLabel = "Searches"
    static let assistantLabel = "Assistant"
    static let aiUsageLabel = "AI Usage"
    static let balanceLabel = "Account Balance"

    static let signedOutMessage = "Kagi rejected the session link or it has expired."

    /// A figure the page reported, with the cap where the page reported one.
    private struct Figure {
        var used: Double
        var limit: Double?
    }

    /// The plan's name and whether its price is a yearly one. The name is nil when the page's price
    /// anchor is missing, so no plan is guessed, and `yearly` is nil when no price named the term.
    private struct Plan {
        var name: String?
        var yearly: Bool?
    }

    // Labels are matched case-insensitively, the most specific first. A phrase label (one with a
    // space or a hyphen) matches a containing title; a single-word label must be the whole title,
    // so the daily table's bare "Searches" heading never poses as a summary.
    private static let searchesLabels = [
        "total searches this period", "searches this period", "trial searches used", "søk"
    ]
    private static let assistantLabels = [
        "assistant interactions this period", "trial assistant interactions used",
        "assistant-interaksjoner", "ai interactions"
    ]
    private static let aiCostLabels = [
        "total ai cost this period (usd)", "total ai cost this period", "ai usage (usd)", "ai usage"
    ]
    private static let balanceLabels = ["account balance", "saldo"]
    private static let renewalLabels = ["next renewal is", "neste fornyelse er"]
    private static let lastPaymentLabels = ["last payment was"]

    static func mapBilling(_ html: String) throws -> ProviderUsage {
        let boxes = KagiBillingHTML.countBoxes(in: html)
        let text = KagiBillingHTML.flattenedText(html)

        // The boxes are asked first: their titles are unambiguous, where the same words elsewhere
        // on the page (the daily table's headings, say) are not.
        let searches = box(boxes, labels: searchesLabels, dollars: false)
            ?? figure(after: searchesLabels, in: text, dollars: false)
        let assistant = box(boxes, labels: assistantLabels, dollars: false)
            ?? figure(after: assistantLabels, in: text, dollars: false)
        let aiCost = box(boxes, labels: aiCostLabels, dollars: true)
            ?? figure(after: aiCostLabels, in: text, dollars: true)
        let balance = figure(after: balanceLabels, in: text, dollars: true)

        let renewal = date(after: renewalLabels, in: text)
        let lastPayment = date(after: lastPaymentLabels, in: text)
        // Subscription months start on the signup date, not necessarily the 1st, so only a page
        // that reports both a last payment and a next renewal names the period's length.
        let periodMs = periodMilliseconds(from: lastPayment, to: renewal)
        let plan = plan(in: text)

        var lines: [MetricLine] = []
        var recognized = false

        if let searches {
            recognized = true
            let cap = searches.limit ?? documentedSearchesCap(plan)
            if let cap, cap > 0 {
                // The documented caps are a last resort and apply only when the plan's name is
                // unambiguous; the page's own cap wins whenever it prints one.
                lines.append(.progress(
                    label: searchesLabel, used: searches.used, limit: cap,
                    format: .count(suffix: "searches"), resetsAt: renewal, periodDurationMs: periodMs
                ))
            } else {
                // A count the page caps nowhere reads as a value with no bar. Unlimited plans
                // land here when the page prints a period count and no cap, so no cap is invented.
                lines.append(.values(
                    label: searchesLabel,
                    values: [MetricValue(number: searches.used, kind: .count, label: "searches")]
                ))
            }
        } else if reportsUnlimited(boxes, labels: searchesLabels, text: text) {
            // The page said Unlimited. That is the period's reading, so the calendar-month table
            // does not replace it, and no bar is drawn.
            recognized = true
            lines.append(.badge(label: searchesLabel, text: "Unlimited"))
        } else if let monthSearches = KagiBillingHTML.calendarMonthSearches(html) {
            // The daily usage table is a calendar-month view, which Kagi's own CLI notes may not
            // match the billing period, so its total reads as a plain value, never a period meter.
            recognized = true
            lines.append(.values(
                label: searchesLabel,
                values: [MetricValue(number: monthSearches, kind: .count, label: "searches")]
            ))
        } else if planUnlimitedSearches(plan) {
            // Professional, Ultimate, Family, Duo, and Team include unlimited searches. With no
            // count on the page, searches read as an Unlimited badge and no cap is invented.
            recognized = true
            lines.append(.badge(label: searchesLabel, text: "Unlimited"))
        }

        if let assistant {
            recognized = true
            if let limit = assistant.limit, limit > 0 {
                lines.append(.progress(
                    label: assistantLabel, used: assistant.used, limit: limit,
                    format: .count(suffix: "interactions"), resetsAt: renewal, periodDurationMs: periodMs
                ))
            } else {
                // Kagi's own docs disagree about the trial's AI cap (100 on one page, 50 on
                // another), so a count no cap accompanies reads as a value; a cap is never invented.
                lines.append(.values(
                    label: assistantLabel,
                    values: [MetricValue(number: assistant.used, kind: .count, label: "interactions")]
                ))
            }
        }

        if let aiCost {
            recognized = true
            if let limit = aiCost.limit, limit > 0 {
                // A plan's pool is not always its list price, so only the page's own
                // used-over-limit figures make a meter.
                lines.append(.progress(
                    label: aiUsageLabel, used: aiCost.used, limit: limit,
                    format: .dollars, resetsAt: renewal, periodDurationMs: periodMs
                ))
            } else {
                lines.append(.values(
                    label: aiUsageLabel,
                    values: [MetricValue(number: aiCost.used, kind: .dollars, label: "spent")]
                ))
            }
        }

        if let balance {
            // An account balance is money held, not a usage cap, so it reads as a value with no
            // bar. An Orion Browser subscription block never names one of these labels, so it
            // never makes a line either.
            recognized = true
            lines.append(.values(
                label: balanceLabel, values: [MetricValue(number: balance.used, kind: .dollars)]
            ))
        }

        guard recognized else {
            // A client that already followed the redirect lands on the sign-in page. The 302 itself
            // is decided before this parse. "Welcome to Kagi" is also the signed-in footer.
            if KagiSignIn.looksLikeSignInPage(html) {
                throw ProviderError.keyRejected(signedOutMessage)
            }
            throw ProviderError.invalidResponse
        }
        return ProviderUsage(plan: plan.name, lines: lines)
    }

    // MARK: Figures

    /// "3/300", "3 / 300", "12 of 300", "$1.25 / $25.00", or "0,00/25,00". The cap is kept only
    /// when a slash or "of" sits between two numbers. Text after the figure is ignored.
    private static func parseFigure(_ raw: String, dollars: Bool) -> Figure? {
        let number: (String) -> Double? = dollars ? { moneyNumber($0) } : { countNumber($0) }
        guard let (usedRaw, afterUsed) = numberToken(in: raw), let used = number(usedRaw) else { return nil }
        guard let afterSeparator = separator(after: afterUsed),
              let (limitRaw, _) = numberToken(in: String(afterSeparator)),
              let limit = number(limitRaw) else {
            return Figure(used: used, limit: nil)
        }
        return Figure(used: used, limit: limit)
    }

    /// The first number token, keeping grouping and decimal separators, and the text after it.
    /// A leading "(USD)" or "USD" is skipped so it does not hide the figure.
    private static func numberToken(in raw: String) -> (String, Substring)? {
        var trimmed = raw.drop(while: { $0.isWhitespace || $0 == "$" || $0 == "€" || $0 == "£" || $0 == ":" })
        if trimmed.first == "(", let close = trimmed.firstIndex(of: ")") {
            trimmed = trimmed[trimmed.index(after: close)...]
                .drop(while: { $0.isWhitespace || $0 == "$" || $0 == "€" || $0 == "£" })
        }
        if trimmed.prefix(3).lowercased() == "usd" {
            let after = trimmed.dropFirst(3)
            if after.first?.isLetter != true {
                trimmed = after.drop(while: { $0.isWhitespace || $0 == "$" || $0 == "€" || $0 == "£" })
            }
        }
        var token = ""
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let character = trimmed[index]
            if character.isNumber || character == "." || character == "," {
                token.append(character)
                index = trimmed.index(after: index)
            } else {
                break
            }
        }
        guard token.contains(where: \.isNumber) else { return nil }
        return (token, trimmed[index...])
    }

    private static func separator(after rest: Substring) -> Substring? {
        let skipped = rest.drop(while: \.isWhitespace)
        if skipped.first == "/" { return skipped.dropFirst() }
        let lower = skipped.prefix(6).lowercased()
        if lower.hasPrefix("out of") { return skipped.dropFirst(6) }
        // "of" only when the next character is not a letter, so "offer" is not a cap.
        if lower.hasPrefix("of"), skipped.dropFirst(2).first?.isLetter != true {
            return skipped.dropFirst(2)
        }
        return nil
    }

    /// Money as the pages write it: "$12.76", "0,00", or "1,234.56". The separator that comes last
    /// is the decimal one, and a lone comma is the decimal comma the Norwegian pages use
    /// ("$0,00/25,00").
    private static func moneyNumber(_ raw: String) -> Double? {
        let digits = String(raw.filter { $0.isNumber || $0 == "." || $0 == "," })
        guard digits.contains(where: \.isNumber) else { return nil }
        guard let dot = digits.lastIndex(of: "."), let comma = digits.lastIndex(of: ",") else {
            return Double(digits.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
        }
        let decimalIsDot = dot > comma
        var normalized = ""
        for character in digits {
            switch character {
            case "." where !decimalIsDot, "," where decimalIsDot:
                continue
            case ".", ",":
                normalized.append(".")
            default:
                normalized.append(character)
            }
        }
        return Double(normalized).flatMap { $0.isFinite ? $0 : nil }
    }

    /// A whole count as the pages write it: only the digits, so grouping commas drop away
    /// ("1,234").
    private static func countNumber(_ raw: String) -> Double? {
        let digits = String(raw.filter(\.isNumber))
        guard !digits.isEmpty else { return nil }
        return Double(digits).flatMap { $0.isFinite ? $0 : nil }
    }

    // MARK: Labels

    /// Labels are tried most specific first, so "Trial Assistant interactions" wins over a
    /// neighboring "AI interactions" box.
    private static func box(_ boxes: [(title: String, value: String)], labels: [String], dollars: Bool) -> Figure? {
        for label in labels {
            for box in boxes where title(box.title, matches: label) {
                if let figure = parseFigure(box.value, dollars: dollars) { return figure }
            }
        }
        return nil
    }

    /// The figure written right after a label ("Total searches this period 3 / 300"). A short
    /// window is enough for the two numbers and the slash or "of" between them.
    private static func figure(after labels: [String], in text: String, dollars: Bool) -> Figure? {
        for label in labels {
            guard let range = text.range(of: label, options: .caseInsensitive) else { continue }
            let rest = text[range.upperBound...].drop(while: { $0.isWhitespace || $0 == ":" || $0 == "," })
            if let figure = parseFigure(String(rest.prefix(48)), dollars: dollars) { return figure }
        }
        return nil
    }

    /// The page's own "Unlimited" (or "no limit"), as a box value or the word after a label.
    private static func reportsUnlimited(
        _ boxes: [(title: String, value: String)], labels: [String], text: String
    ) -> Bool {
        for label in labels {
            for box in boxes where title(box.title, matches: label) && isUnlimited(box.value) { return true }
            guard let range = text.range(of: label, options: .caseInsensitive) else { continue }
            let rest = text[range.upperBound...].drop(while: { $0.isWhitespace || $0 == ":" })
            if isUnlimited(String(rest.prefix(24))) { return true }
        }
        return false
    }

    private static func isUnlimited(_ raw: String) -> Bool {
        let folded = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        if folded.hasPrefix("∞") { return true }
        let words = folded.split(whereSeparator: \.isWhitespace).prefix(2).map(String.init)
        if words.first == "unlimited" || words.first == "ubegrenset" { return true }
        return words.count >= 2 && words[0] == "no" && words[1] == "limit"
    }

    private static func title(_ boxTitle: String, matches label: String) -> Bool {
        let title = boxTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let phrase = label.contains { $0.isWhitespace || $0 == "-" }
        return phrase ? title.contains(label.lowercased()) : title == label.lowercased()
    }

    /// The first `YYYY-MM-DD` date within a short window after a label.
    private static func date(after labels: [String], in text: String) -> Date? {
        for label in labels {
            guard let range = text.range(of: label, options: .caseInsensitive) else { continue }
            if let date = firstISODate(in: String(text[range.upperBound...].prefix(80))) { return date }
        }
        return nil
    }

    /// `YYYY-MM-DD` at UTC midnight, so a displayed reset does not shift with the local zone.
    /// A day the month does not have is nil, rather than rolling into the next month.
    static func utcDate(from iso: String) -> Date? {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              year >= 2000, year <= 2200
        else { return nil }
        let monthText = month < 10 ? "0\(month)" : String(month)
        let dayText = day < 10 ? "0\(day)" : String(day)
        return CairnISO8601.utcDay(from: "\(year)-\(monthText)-\(dayText)")
    }

    private static func firstISODate(in window: String) -> Date? {
        let characters = Array(window)
        guard characters.count >= 10 else { return nil }
        for index in 0...(characters.count - 10) {
            let boundedBefore = index == 0 || !characters[index - 1].isNumber
            let boundedAfter = index + 10 == characters.count || !characters[index + 10].isNumber
            guard boundedBefore, boundedAfter,
                  characters[index].isNumber, characters[index + 3].isNumber, characters[index + 4] == "-",
                  characters[index + 5].isNumber, characters[index + 6].isNumber, characters[index + 7] == "-",
                  characters[index + 8].isNumber, characters[index + 9].isNumber else { continue }
            if let date = utcDate(from: String(characters[index..<(index + 10)])) { return date }
        }
        return nil
    }

    private static func periodMilliseconds(from lastPayment: Date?, to renewal: Date?) -> Int? {
        guard let lastPayment, let renewal else { return nil }
        let seconds = renewal.timeIntervalSince(lastPayment)
        // A billing period runs from weeks to about a year; anything else is misread text.
        guard seconds > 0, seconds <= 366 * 24 * 3600 else { return nil }
        return ProviderParse.int(seconds * 1000)
    }

    /// The plan's name, anchored on the price printed beside it ("Starter $10 (+tax) per month").
    /// A "Current Plan" heading, when the page prints one, moves the anchor there, since a Switch
    /// Plan block lists other plans with their prices too. The name run stops at punctuation, only
    /// the last three words count, figures never do, and any plan-listing prefix the page prints is
    /// trimmed. The exact live wording is unverified.
    private static func plan(in text: String) -> Plan {
        let anchor = planAnchor(in: text)
        // With a plan heading, only the price beside it counts. A Switch Plan list further down
        // also prints "per month", and that price belongs to a different plan.
        let afterAnchor = anchor == text.startIndex ? Substring(text) : text[anchor...].prefix(160)
        // The earliest period wording is the plan's own: "Starter $100 per year ($8.33 per month)"
        // is yearly, and a later "per month" must neither win nor shift the price anchor.
        let found = periodMarkers.compactMap { marker -> (range: Range<Substring.Index>, yearly: Bool)? in
            afterAnchor.range(of: marker.text, options: .caseInsensitive).map { (range: $0, yearly: marker.yearly) }
        }.min { $0.range.lowerBound < $1.range.lowerBound }
        guard let found, let dollar = afterAnchor[..<found.range.lowerBound].lastIndex(of: "$") else {
            return Plan(name: namedPlan(in: text), yearly: nil)
        }
        let run = nameRun(before: dollar, in: afterAnchor)
        // Only the words nearest the price count; the figures other boxes print never do, and any
        // plan-listing prefix the page prints ("Current Plan", "Switch Plan") is trimmed from
        // their front.
        var words = run.split(separator: " ").suffix(6).map(String.init)
            .filter { $0.contains(where: \.isLetter) }
        // Drop listing prefixes and table chrome that can sit just before the price
        // ("Date Searches Ultimate $25"), without inventing a closed vocabulary that would
        // erase a real multi-word plan such as "Ultimate Octopus".
        let noise = [
            "current", "plan", "switch", "your", "the", "this", "period", "used", "total", "type",
            "date", "searches", "search", "assistant", "billing", "box", "count", "num", "title",
            "unlimited", "monthly", "yearly", "annual", "annually", "billed"
        ]
        words = words.filter { word in
            let lower = word.lowercased()
            if noise.contains(lower) { return false }
            // Flattened table headers can glue into "DateSearches".
            if lower.contains("search") || lower.contains("date") { return false }
            return true
        }
        let unique: [String] = {
            var seen: [String] = []
            for word in words where seen.last?.lowercased() != word.lowercased() {
                seen.append(word)
            }
            return Array(seen.suffix(3))
        }()
        let name = unique.map { canonicalCasing($0) }.joined(separator: " ")

        let priced = Plan(name: name.nilIfEmpty, yearly: found.yearly)
        if priced.name != nil { return priced }
        return Plan(name: namedPlan(in: text), yearly: priced.yearly)
    }

    /// "Current Plan" or "Plan Type" moves the price anchor past a Switch Plan list.
    private static func planAnchor(in text: String) -> String.Index {
        for phrase in ["current plan", "plan type", "your plan"] {
            if let range = text.range(of: phrase, options: .caseInsensitive) { return range.upperBound }
        }
        return text.startIndex
    }

    /// A plan named without a price, in a short window after the plan heading. Up to two known
    /// words, so "Team Ultimate" stays both words.
    private static func namedPlan(in text: String) -> String? {
        let known = knownPlanWords
        for phrase in ["current plan", "plan type", "your plan"] {
            guard let range = text.range(of: phrase, options: .caseInsensitive) else { continue }
            let words = text[range.upperBound...].prefix(48)
                .split(whereSeparator: { !$0.isLetter }).map { String($0).lowercased() }
            var chosen: [String] = []
            for word in words {
                if known.contains(word) {
                    // "Plan Type Trial" followed by "Trial searches" must stay one "Trial",
                    // while "Team Ultimate" still keeps both distinct words.
                    if chosen.last == word { break }
                    chosen.append(word)
                    if chosen.count == 2 { break }
                } else if !chosen.isEmpty {
                    break
                }
            }
            if !chosen.isEmpty {
                return chosen.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            }
        }
        return nil
    }

    /// The period wordings that follow a plan's price, with whether each one is a yearly term.
    private static let periodMarkers: [(text: String, yearly: Bool)] = [
        ("per month", false), ("/ month", false), ("/month", false), ("per måned", false),
        ("per year", true), ("/ year", true), ("/year", true), ("per annum", true), ("per år", true)
    ]

    private static let knownPlanWords = ["ultimate", "professional", "starter", "family", "trial", "duo", "team"]

    /// A shouted or lowercased plan word ("STARTER") reads as the plan's usual "Starter"; any other
    /// word keeps the page's own casing.
    private static func canonicalCasing(_ word: String) -> String {
        let lower = word.lowercased()
        guard knownPlanWords.contains(lower) else { return word }
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    /// The words running up to the price, stopping at any punctuation or symbol a plan's name
    /// never carries.
    private static func nameRun(before dollar: Substring.Index, in text: Substring) -> Substring {
        var start = dollar
        while start > text.startIndex {
            let previous = text.index(before: start)
            let character = text[previous]
            let inName = character.isLetter || character.isNumber || character == "-" || character.isWhitespace
            guard inName else { break }
            start = previous
        }
        return text[start..<dollar]
    }

    // MARK: Plan caps

    /// Plans whose searches are unlimited, so no cap is ever invented for them. Family and Duo are
    /// Professional seats, and Team is Professional or Ultimate per member.
    private static let unlimitedSearchesPlans = ["professional", "ultimate", "family", "duo", "team"]

    /// The search caps Kagi documents, a last resort for a page that reports a count but no cap,
    /// and only when the plan's name is unambiguous: Starter 300 a month, 3,600 for a yearly
    /// term, Trial 100. The trial's AI cap is deliberately absent: Kagi's own pages disagree.
    private static func documentedSearchesCap(_ plan: Plan) -> Double? {
        guard let name = plan.name?.lowercased() else { return nil }
        guard !unlimitedSearchesPlans.contains(where: { name.contains($0) }) else { return nil }
        // Starter's cap depends on the term, so a page that names no price gets no cap.
        if name.contains("starter") { return plan.yearly.map { $0 ? 3600 : 300 } }
        if name.contains("trial") { return 100 }
        return nil
    }

    private static func planUnlimitedSearches(_ plan: Plan) -> Bool {
        guard let name = plan.name?.lowercased() else { return false }
        return unlimitedSearchesPlans.contains { name.contains($0) }
    }
}
