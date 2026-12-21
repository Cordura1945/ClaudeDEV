import Foundation

/// Look only at the live rows of the existing Foundry terminal, never scrollback.
/// An empty selection or search field must never be treated as the chat editor.
struct DEVPrompt: Equatable {
    enum Mode: Equatable { case unknown, editor, busy, picker, question }
    let mode: Mode
    let value: String
    let lines: [String]
    let bracketed: Bool
    var idle: Bool { mode == .editor && value.isEmpty }

    init(_ screen: TerminalScreen) {
        let visible = screen.lines
        var rows = visible.map(TerminalScreen.text)
        while rows.last == "" { rows.removeLast() }
        lines = rows
        bracketed = screen.bracketedPaste
        let result = Self.inspect(rows)
        mode = result.0
        if let index = result.2, !result.1.isEmpty, !result.1.contains("\n"),
           visible.indices.contains(index) {
            // Inline suggestions are painted dim after the inverse video cursor.
            let chars = visible[index].dropFirst(2).filter { $0.ch != " " }
            let suggestion = chars.count > 2 && chars.dropFirst().allSatisfy { $0.style.dim }
                && (chars.first?.style.inverse == true || chars.first?.style.dim == true)
            value = suggestion ? "" : result.1
        } else { value = result.1 }
    }
    private static func inspect(_ rows: [String]) -> (Mode, String, Int?) {
        func trim(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces) }
        func rule(_ line: String) -> Bool {
            let line = trim(line)
            return line.count >= 8 && line.allSatisfy { "─━╌╍-".contains($0) }
        }
        let separators = rows.indices.filter { rule(rows[$0]) }
        let lastRule = separators.last ?? -1
        let footer = rows.dropFirst(lastRule + 1).suffix(8).joined(separator: "\n").lowercased()
        if footer.contains("esc to interrupt") || footer.contains("esc to cancel ·") { return (.busy, "", nil) }
        if footer.contains("esc to close") || footer.contains("type to search") ||
           footer.contains("no sessions match") || footer.contains("select model") ||
           footer.contains("resume session") || footer.contains("enter to select") {
            return (.picker, "", nil)
        }
        if footer.contains("do you want to proceed") || footer.contains("yes, allow") ||
           footer.contains("esc to reject") || footer.contains("trust this folder") ||
           footer.contains("enter to confirm") || footer.contains("esc to cancel") {
            return (.question, "", nil)
        }
        guard separators.count >= 2 else { return (.unknown, "", nil) }
        let start = separators[separators.count - 2] + 1
        guard start < lastRule, rows.count - lastRule <= 9 else { return (.unknown, "", nil) }
        let first = trim(rows[start])
        guard let marker = first.first, "❯›❱>".contains(marker),
              first.count == 1 || first.dropFirst().first == " " else { return (.unknown, "", nil) }
        let more = rows[(start+1)..<lastRule].map(trim)
        // Numbered choices are not a prompt, even if surrounded by rules.
        if more.contains(where: { $0.hasPrefix("2.") || $0.hasPrefix("2)") }) &&
            (first.hasPrefix("❯ 1.") || first.hasPrefix("❯ 1)")) { return (.question, "", nil) }
        let input = ([trim(String(first.dropFirst()))] + more).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (.editor, input, start)
    }
    /// Wait for Claude's editor to paint the paste before submitting Return.
    /// Wrapping and leading spaces vary with the terminal width.
    func echoes(_ text: String) -> Bool {
        guard mode == .editor, !value.isEmpty else { return false }
        if value == text { return true }
        if value.hasPrefix("[Pasted text #"), value.hasSuffix("]"), bracketed,
           text.contains("\n") || text.count > 500 {
            return value.range(of: #"^\[Pasted text #\d+(?: \+\d+ lines?)?\]$"#, options: .regularExpression) != nil
        }
        guard value.contains("\n") || text.contains("\n") || text.contains("\t") else { return false }
        return value.filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace }
    }
    static func matches(_ text: String, _ received: String) -> Bool {
        func normalize(_ s: String) -> String {
            s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let incoming = normalize(received)
        if normalize(text) == incoming { return true }
        let parts = incoming.components(separatedBy: "\n")
        return parts.count > 2 && parts[0].hasPrefix("<pasted_content id=")
            && parts.last == "</pasted_content>" && normalize(parts.dropFirst().dropLast().joined(separator: "\n")) == normalize(text)
    }
}
