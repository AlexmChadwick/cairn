import Foundation

/// The billing page's boxes, daily table, and readable text. Class names copied into a script are
/// skipped, and a hyphenated class is accepted alongside the underscored one.
enum KagiBillingHTML {
    private static let countTitleMarkers = ["billing_box_count_title", "billing-box-count-title"]
    private static let countValueMarkers = ["billing_box_count_num", "billing-box-count-num"]

    /// The billing boxes' title and number pairs. Anything the parser does not recognize by title,
    /// the Orion Browser block included, is left alone.
    static func countBoxes(in html: String) -> [(title: String, value: String)] {
        let html = withoutEmbedded(html)
        var boxes: [(title: String, value: String)] = []
        var cursor = html.startIndex
        while let title = nextElement(countTitleMarkers, in: html, from: cursor),
              let value = nextElement(countValueMarkers, in: html, from: title.end) {
            boxes.append((flattenedText(title.text), flattenedText(value.text)))
            guard value.end > cursor else { break }
            cursor = value.end
        }
        return boxes
    }

    /// The searches of the newest daily usage table, its column chosen by its header's name and
    /// never by its position. Rows are skipped when they do not carry a number there, and a table
    /// with no data rows reads as no data.
    static func calendarMonthSearches(_ html: String) -> Double? {
        let html = withoutEmbedded(html)
        var newest: Double?
        var cursor = html.startIndex
        while let table = html.range(of: "<table", options: .caseInsensitive, range: cursor..<html.endIndex),
              let tableEnd = html.range(of: "</table>", options: .caseInsensitive, range: table.upperBound..<html.endIndex) {
            if let searches = tableSearches(in: String(html[table.upperBound..<tableEnd.lowerBound])) {
                newest = searches
            }
            cursor = tableEnd.upperBound
        }
        return newest
    }

    /// The readable text of a page or a fragment: script and style blocks, comments, and tags are
    /// gone, entities are decoded, and whitespace collapses to single spaces. Values get the same
    /// treatment, so `<span>$12.76</span>/20.00` reads `$12.76/20.00`.
    static func flattenedText(_ html: String) -> String {
        let withoutBlocks = withoutEmbedded(html)
        var withoutTags = ""
        var insideTag = false
        var tag = ""
        for character in withoutBlocks {
            switch character {
            case "<":
                insideTag = true
                tag = ""
            case ">":
                insideTag = false
                // A block boundary is a word boundary, so `<p>42</p><p>Starter` never glues into
                // "42Starter". Inline tags stay seamless, so `<span>$12.76</span>/20.00` still
                // reads `$12.76/20.00`.
                if blockTags.contains(tagName(tag)) { withoutTags.append(" ") }
            default:
                if insideTag { tag.append(character) } else { withoutTags.append(character) }
            }
        }
        // `&` decodes last, so an escaped entity never decodes twice.
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                                    ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
            withoutTags = withoutTags.replacingOccurrences(of: entity, with: character)
        }
        return withoutTags.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let blockTags: Set<String> = [
        "p", "div", "br", "li", "ul", "ol", "tr", "td", "th", "table", "thead", "tbody",
        "section", "article", "header", "footer", "main", "nav", "aside",
        "h1", "h2", "h3", "h4", "h5", "h6", "dt", "dd", "dl", "hr", "form", "label", "button"
    ]

    /// The lowercased element name of a tag's inner text: `/p`, `div class="x"`, `br/` all name
    /// their element.
    private static func tagName(_ tag: String) -> String {
        let trimmed = tag.drop { $0 == "/" || $0.isWhitespace }
        return String(trimmed.prefix { $0.isLetter || $0.isNumber }).lowercased()
    }

    /// Script, style, and comments are not billing markup. A class name copied into one of them
    /// must not become a box, and a closing tag written inside one must not end a box early.
    private static func withoutEmbedded(_ html: String) -> String {
        var result = html
        for (open, close) in [("<script", "</script>"), ("<style", "</style>"), ("<!--", "-->")] {
            while let openRange = result.range(of: open, options: .caseInsensitive),
                  let closeRange = result.range(
                    of: close, options: .caseInsensitive, range: openRange.upperBound..<result.endIndex) {
                result.removeSubrange(openRange.lowerBound..<closeRange.upperBound)
            }
        }
        return result
    }

    /// The text of the element whose class names a billing count, the first real tag after `from`.
    /// A copy of the class name inside a script is skipped. The closing tag matches the element.
    private static func nextElement(_ markers: [String], in html: String, from start: String.Index)
        -> (text: String, end: String.Index)? {
        var cursor = start
        while cursor < html.endIndex {
            guard let found = firstMarker(markers, in: html, from: cursor) else { return nil }
            if isInsideTag(found.lowerBound, in: html),
               let tagEnd = html[found.upperBound...].firstIndex(of: ">"),
               let name = elementName(at: found.lowerBound, in: html),
               let close = html.range(
                of: "</\(name)>", options: .caseInsensitive, range: html.index(after: tagEnd)..<html.endIndex) {
                return (String(html[html.index(after: tagEnd)..<close.lowerBound]), close.upperBound)
            }
            cursor = found.upperBound
        }
        return nil
    }

    private static func firstMarker(_ markers: [String], in html: String, from start: String.Index) -> Range<String.Index>? {
        markers.compactMap { html.range(of: $0, options: .caseInsensitive, range: start..<html.endIndex) }
            .min { $0.lowerBound < $1.lowerBound }
    }

    private static func isInsideTag(_ index: String.Index, in html: String) -> Bool {
        let prefix = html[..<index]
        guard let open = prefix.lastIndex(of: "<") else { return false }
        guard let close = prefix.lastIndex(of: ">") else { return true }
        return open > close
    }

    private static func elementName(at marker: String.Index, in html: String) -> String? {
        guard let tagStart = html[..<marker].lastIndex(of: "<") else { return nil }
        let name = html[html.index(after: tagStart)...].prefix(while: { $0.isLetter || $0.isNumber })
        let tag = String(name).lowercased()
        return tag.isEmpty ? nil : tag
    }

    private static func tableSearches(in block: String) -> Double? {
        let headers = cells(of: block, tag: "th")
        // The Date column proves it is the usage table; the Searches column carries the figures.
        guard headers.contains(where: { $0.lowercased().contains("date") }),
              let column = headers.firstIndex(where: { $0.lowercased().contains("searches") }) else { return nil }
        var total = 0.0
        var rows = 0
        var cursor = block.startIndex
        while let row = block.range(of: "<tr", options: .caseInsensitive, range: cursor..<block.endIndex),
              let rowEnd = block.range(of: "</tr>", options: .caseInsensitive, range: row.upperBound..<block.endIndex) {
            cursor = rowEnd.upperBound
            let cells = cells(of: String(block[row.upperBound..<rowEnd.lowerBound]), tag: "td")
            guard cells.count > column else { continue }
            guard let count = countNumber(cells[column]) else { continue }
            total += count
            rows += 1
        }
        return rows == 0 ? nil : total
    }

    private static func cells(of block: String, tag: String) -> [String] {
        var cells: [String] = []
        var cursor = block.startIndex
        while let open = block.range(of: "<\(tag)", options: .caseInsensitive, range: cursor..<block.endIndex) {
            // "<trick" must not open a "<tr"; the character after the name ends it.
            guard open.upperBound == block.endIndex || !block[open.upperBound].isLetter,
                  let close = block.range(of: "</\(tag)>", options: .caseInsensitive, range: open.upperBound..<block.endIndex) else {
                cursor = open.upperBound
                continue
            }
            cells.append(flattenedText(String(block[open.upperBound..<close.lowerBound])))
            cursor = close.upperBound
        }
        return cells
    }

    /// A whole count as the pages write it: only the digits, so grouping commas drop away.
    private static func countNumber(_ raw: String) -> Double? {
        let digits = String(raw.filter(\.isNumber))
        guard !digits.isEmpty else { return nil }
        return Double(digits)
    }
}
