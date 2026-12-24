import Foundation

/// Block-level Markdown for answers: headings, lists, quotes, tables, rules and fenced code.
/// Inline styling (bold, italic, `code`, links) comes from Foundation's Markdown parser (CCMarkdown.swift).
/// Foundation only: unit tested without UIKit.
enum CCMarkdown {
    enum Block: Equatable {
        case paragraph(String)
        case heading(Int, String)
        case bullet([ListItem])
        case quote(String)
        case code(language: String, text: String, closed: Bool)
        case table(header: [String], rows: [[String]])
        case rule
    }
    struct ListItem: Equatable { let marker: String; let level: Int; let text: String; let done: Bool? }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var list: [ListItem] = []
        var quote: [String] = []
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")[...]
        func flushParagraph() { if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] } }
        func flushList() { if !list.isEmpty { blocks.append(.bullet(list)); list = [] } }
        func flushQuote() { if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] } }
        func flushAll() { flushParagraph(); flushList(); flushQuote() }
        while let raw = lines.popFirst() {
            let line = raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Fenced code.
            if trimmed.hasPrefix("~~~") || trimmed.hasPrefix("```") && !trimmed.drop(while: { $0 == "`" }).contains("`") {
                flushAll()
                // The block ends at a line of at least as many of the same marks and nothing else.
                let mark = trimmed.first!
                let length = trimmed.prefix { $0 == mark }.count
                let indent = line.prefix { $0 == " " }.count
                let language = String(trimmed.dropFirst(length)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                var closed = false
                while let next = lines.popFirst() {
                    let t = next.trimmingCharacters(in: .whitespaces)
                    if t.count >= length, t.allSatisfy({ $0 == mark }) { closed = true; break }
                    // In a list the whole block is indented: that is not part of the code.
                    code.append(String(next.dropFirst(min(indent, next.prefix { $0 == " " }.count))))
                }
                blocks.append(.code(language: language, text: code.joined(separator: "\n"), closed: closed))
                continue
            }
            if trimmed.isEmpty { flushAll(); continue }
            // Headings.
            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix { $0 == "#" }.count
                if hashes <= 6, trimmed.dropFirst(hashes).first == " " {
                    flushAll()
                    blocks.append(.heading(hashes, String(trimmed.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }
            // Rules.
            if trimmed.count >= 3, Set(trimmed.replacingOccurrences(of: " ", with: "")).count == 1,
               let c = trimmed.first, "-*_".contains(c) {
                flushAll(); blocks.append(.rule); continue
            }
            // Tables: a header row, a separator row, then rows.
            if trimmed.hasPrefix("|"), let sep = lines.first, isTableSeparator(sep) {
                flushAll()
                _ = lines.popFirst()
                let header = cells(trimmed)
                var rows: [[String]] = []
                while let next = lines.first, next.trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(cells(next.trimmingCharacters(in: .whitespaces)))
                    _ = lines.popFirst()
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }
            // Quotes.
            if trimmed.hasPrefix(">") {
                flushParagraph(); flushList()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            // Lists.
            if let item = listItem(line) {
                flushParagraph(); flushQuote()
                list.append(item)
                continue
            }
            // A continuation line of a list item.
            if !list.isEmpty, line.hasPrefix("  ") {
                let last = list.removeLast()
                list.append(ListItem(marker: last.marker, level: last.level, text: last.text + " " + trimmed, done: last.done))
                continue
            }
            flushList(); flushQuote()
            paragraph.append(line)
        }
        flushAll()
        return blocks
    }
    static func listItem(_ line: String) -> ListItem? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.count
        let rest = line.dropFirst(indent)
        let level = min(indent / 2, 4)
        for m in ["- ", "* ", "+ ", "• "] where rest.hasPrefix(m) {
            var text = String(rest.dropFirst(m.count))
            var done: Bool?
            if text.hasPrefix("[ ] ") { done = false; text = String(text.dropFirst(4)) }
            else if text.lowercased().hasPrefix("[x] ") { done = true; text = String(text.dropFirst(4)) }
            return ListItem(marker: "•", level: level, text: text, done: done)
        }
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count <= 3 {
            let after = rest.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return ListItem(marker: String(digits) + ".", level: level, text: String(after.dropFirst(2)), done: nil)
            }
        }
        return nil
    }
    static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("|") || t.hasPrefix(":") || t.hasPrefix("-"), t.contains("-") else { return false }
        return t.allSatisfy { "|:- ".contains($0) }
    }
    static func cells(_ row: String) -> [String] {
        var r = row
        if r.hasPrefix("|") { r.removeFirst() }
        if r.hasSuffix("|"), !r.hasSuffix("\\|") { r.removeLast() }
        // "\\|" is a bar in a cell, and so is one inside `code`.
        var cells = [""], escaped = false, code = false
        for c in r {
            if escaped { cells[cells.count - 1] += c == "|" ? "|" : "\\" + String(c); escaped = false }
            else if c == "\\" { escaped = true }
            else if c == "|" && !code { cells.append("") }
            else { if c == "`" { code.toggle() }; cells[cells.count - 1].append(c) }
        }
        if escaped { cells[cells.count - 1] += "\\" }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
