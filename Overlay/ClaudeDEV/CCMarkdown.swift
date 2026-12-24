import SwiftUI
import UIKit

extension CCMarkdown {
    /// `size`: of the text around it, so `code` sits well in it.
    static func inline(_ text: String, size: CGFloat = 17) -> AttributedString {
        guard var out = try? AttributedString(markdown: text, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)) else { return AttributedString(text) }
        for run in out.runs where run.inlinePresentationIntent?.contains(.code) == true {
            out[run.range].font = .system(size: size - 2, design: .monospaced)
            out[run.range].backgroundColor = DEVStyle.bubble
        }
        return out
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
                        Text(CCMarkdown.inline(cell, size: 14)).font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .frame(minWidth: 70, maxWidth: 260, alignment: .leading)
                    }
                }.background(DEVStyle.bubble)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(0..<header.count, id: \.self) { i in
                            Text(CCMarkdown.inline(i < row.count ? row[i] : "", size: 14)).font(.system(size: 14))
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
