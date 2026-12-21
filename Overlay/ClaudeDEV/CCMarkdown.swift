import SwiftUI
import UIKit

/// Block-level Markdown for answers: headings, lists, quotes, tables, rules and fenced code.
/// Inline styling (bold, italic, `code`, links) comes from Foundation's Markdown parser.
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
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushAll()
                let fence = String(trimmed.prefix(3))
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                var closed = false
                while let next = lines.popFirst() {
                    if next.trimmingCharacters(in: .whitespaces).hasPrefix(fence) { closed = true; break }
                    code.append(next)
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
               let c = trimmed.first, "-*_".contains(c), paragraph.isEmpty {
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
        if r.hasSuffix("|") { r.removeLast() }
        return r.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible))) ?? AttributedString(text)
    }
}

struct CCMarkdownView: View {
    let text: String
    var streaming = false
    var body: some View {
        let blocks = CCMarkdown.parse(text)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func view(for block: CCMarkdown.Block) -> some View {
        switch block {
        case .paragraph(let s):
            Text(CCMarkdown.inline(s)).font(.system(size: 17)).lineSpacing(4)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let s):
            Text(CCMarkdown.inline(s))
                .font(level == 1 ? .system(size: 24, weight: .semibold, design: .serif) : level == 2 ? .system(size: 20, weight: .semibold, design: .serif) : .system(size: 17, weight: .semibold))
                .padding(.top, level <= 2 ? 6 : 2)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let done = item.done {
                            Image(systemName: done ? "checkmark.square.fill" : "square")
                                .foregroundStyle(done ? DEVStyle.accent : DEVStyle.muted).font(.system(size: 15))
                        } else {
                            Text(item.marker).font(.system(size: 17)).foregroundStyle(DEVStyle.muted)
                                .frame(minWidth: item.marker == "•" ? 10 : 22, alignment: .trailing)
                        }
                        Text(CCMarkdown.inline(item.text)).font(.system(size: 17)).lineSpacing(3)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.level) * 18)
                }
            }
        case .quote(let s):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(DEVStyle.line).frame(width: 3)
                Text(CCMarkdown.inline(s)).font(.system(size: 17)).foregroundStyle(DEVStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .code(let language, let code, let closed):
            CCCodeBlock(language: language, code: code, live: streaming && !closed)
        case .table(let header, let rows):
            CCTable(header: header, rows: rows)
        case .rule:
            Rectangle().fill(DEVStyle.line).frame(height: 1).padding(.vertical, 4)
        }
    }
}

struct CCCodeBlock: View {
    let language: String
    let code: String
    var live = false
    @State private var copied = false
    init(language: String, code: String, live: Bool = false) { self.language = language; self.code = code; self.live = live }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language.isEmpty ? "Code" : language)
                    .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(DEVStyle.muted)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    withAnimation(.easeOut(duration: 0.2)) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation { copied = false } }
                } label: {
                    Label(copied ? "Kopiert" : "Kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(DEVStyle.muted)
                        .frame(minHeight: 30).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(live)
                ShareLink(item: code) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DEVStyle.muted).frame(width: 30, height: 30).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(live).accessibilityLabel("Code teilen")
            }
            .padding(.leading, 12).padding(.trailing, 6)
            Rectangle().fill(DEVStyle.line).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(live || code.count > 60_000 ? AttributedString(code) : SyntaxHighlighter.highlight(code, language: language))
                    .font(.system(size: 13, design: .monospaced)).lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(12)
            }
        }
        .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DEVStyle.line, lineWidth: 1))
    }
}

struct CCTable: View {
    let header: [String]
    let rows: [[String]]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        Text(CCMarkdown.inline(cell)).font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .frame(minWidth: 70, maxWidth: 260, alignment: .leading)
                    }
                }.background(DEVStyle.bubble)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(0..<header.count, id: \.self) { i in
                            Text(CCMarkdown.inline(i < row.count ? row[i] : "")).font(.system(size: 14))
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .frame(minWidth: 70, maxWidth: 260, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DEVStyle.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}
