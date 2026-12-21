import SwiftUI
import UIKit

/// Einfache Syntax-Hervorhebung für Codeblöcke (HTML, CSS, JS, Swift, Python, JSON …).
enum SyntaxHighlighter {
    private enum Token: UInt8 {
        case plain = 0, keyword, string, comment, number, type, tag, attribute, property
    }

    private struct Rule {
        let regex: NSRegularExpression
        let token: Token
        let group: Int
    }

    private static let maxLength = 80_000
    private static var cache: [Int: AttributedString] = [:]

    static func highlight(_ code: String, language: String) -> AttributedString {
        let family = Self.family(for: language, code: code)
        var hasher = Hasher()
        hasher.combine(code)
        hasher.combine(family)
        let key = hasher.finalize()
        if let cached = cache[key] { return cached }

        let result: AttributedString
        if code.utf16.count > maxLength || family == "plain" {
            result = AttributedString(code)
        } else {
            result = build(code, rules: rules(for: family))
        }
        if cache.count > 60 { cache.removeAll() }
        cache[key] = result
        return result
    }

    // MARK: Aufbau

    /// Farbbereiche für den Editor (UIKit), z. B. für einen UITextView.
    static func colorRuns(_ code: String, language: String, maxLength: Int = 200_000) -> [(NSRange, UIColor)] {
        let family = Self.family(for: language, code: code)
        guard family != "plain", code.utf16.count <= maxLength else { return [] }
        let tokens = tokenArray(code, rules: rules(for: family))
        var runs: [(NSRange, UIColor)] = []
        var start = 0
        while start < tokens.count {
            let token = tokens[start]
            var end = start + 1
            while end < tokens.count && tokens[end] == token { end += 1 }
            if let color = uiColor(for: Token(rawValue: token) ?? .plain) {
                runs.append((NSRange(location: start, length: end - start), color))
            }
            start = end
        }
        return runs
    }

    private static func tokenArray(_ code: String, rules: [Rule]) -> [UInt8] {
        let length = (code as NSString).length
        var tokens = [UInt8](repeating: 0, count: length)
        let full = NSRange(location: 0, length: length)
        for rule in rules {
            rule.regex.enumerateMatches(in: code, options: [], range: full) { match, _, _ in
                guard let match else { return }
                let range = rule.group < match.numberOfRanges ? match.range(at: rule.group) : match.range
                guard range.location != NSNotFound, range.length > 0 else { return }
                let end = min(length, range.location + range.length)
                var i = range.location
                while i < end {
                    tokens[i] = rule.token.rawValue
                    i += 1
                }
            }
        }
        return tokens
    }

    private static func uiColor(for token: Token) -> UIColor? {
        func dynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
            UIColor { $0.userInterfaceStyle == .dark ? UIColor(devHex: dark) : UIColor(devHex: light) }
        }
        switch token {
        case .plain: return nil
        case .keyword: return dynamic(0xAD3DA4, 0xFC5FA3)
        case .string: return dynamic(0xC41A16, 0xFC6A5D)
        case .comment: return dynamic(0x707F8C, 0x7F8C98)
        case .number: return dynamic(0x1C00CF, 0xD0BF69)
        case .type: return dynamic(0x0B4F79, 0x5DD8FF)
        case .tag: return dynamic(0x0F68A0, 0x6BDFFF)
        case .attribute: return dynamic(0x815F03, 0xD9C97C)
        case .property: return dynamic(0x326D74, 0x67B7A4)
        }
    }

    private static func build(_ code: String, rules: [Rule]) -> AttributedString {
        let ns = code as NSString
        let length = ns.length
        var tokens = [UInt8](repeating: 0, count: length)
        let full = NSRange(location: 0, length: length)

        for rule in rules {
            rule.regex.enumerateMatches(in: code, options: [], range: full) { match, _, _ in
                guard let match else { return }
                let range = rule.group < match.numberOfRanges ? match.range(at: rule.group) : match.range
                guard range.location != NSNotFound, range.length > 0 else { return }
                let end = min(length, range.location + range.length)
                var i = range.location
                while i < end {
                    tokens[i] = rule.token.rawValue
                    i += 1
                }
            }
        }

        var result = AttributedString()
        var start = 0
        while start < length {
            let token = tokens[start]
            var end = start + 1
            while end < length && tokens[end] == token { end += 1 }
            var piece = AttributedString(ns.substring(with: NSRange(location: start, length: end - start)))
            if let color = color(for: Token(rawValue: token) ?? .plain) {
                piece.foregroundColor = color
            }
            result.append(piece)
            start = end
        }
        return result
    }

    private static func color(for token: Token) -> Color? {
        switch token {
        case .plain: return nil
        case .keyword: return Color.devDynamic(light: 0xAD3DA4, dark: 0xFC5FA3)
        case .string: return Color.devDynamic(light: 0xC41A16, dark: 0xFC6A5D)
        case .comment: return Color.devDynamic(light: 0x707F8C, dark: 0x7F8C98)
        case .number: return Color.devDynamic(light: 0x1C00CF, dark: 0xD0BF69)
        case .type: return Color.devDynamic(light: 0x0B4F79, dark: 0x5DD8FF)
        case .tag: return Color.devDynamic(light: 0x0F68A0, dark: 0x6BDFFF)
        case .attribute: return Color.devDynamic(light: 0x815F03, dark: 0xD9C97C)
        case .property: return Color.devDynamic(light: 0x326D74, dark: 0x67B7A4)
        }
    }

    // MARK: Sprachen

    private static func family(for language: String, code: String) -> String {
        switch language.lowercased() {
        case "html", "htm", "xhtml", "xml", "svg", "vue", "plist":
            return "markup"
        case "css", "scss", "less":
            return "css"
        case "json", "jsonc":
            return "json"
        case "python", "py", "ruby", "rb", "bash", "sh", "zsh", "shell", "yaml", "yml", "toml", "ini", "dockerfile", "makefile", "r", "perl", "pl":
            return "hash"
        case "sql":
            return "sql"
        case "swift", "javascript", "js", "jsx", "mjs", "typescript", "ts", "tsx", "java", "kotlin", "kt", "c", "h", "cpp", "c++", "hpp", "cs", "csharp", "go", "rust", "rs", "php", "dart", "objc", "m", "groovy", "scala", "gradle":
            return "clike"
        case "", "text", "txt", "plaintext", "markdown", "md":
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("<") { return "markup" }
            return "plain"
        default:
            return "clike"
        }
    }

    private static var ruleCache: [String: [Rule]] = [:]

    private static func rules(for family: String) -> [Rule] {
        if let cached = ruleCache[family] { return cached }
        var list: [Rule] = []

        func add(_ pattern: String, _ token: Token, group: Int = 0, options: NSRegularExpression.Options = []) {
            if let regex = try? NSRegularExpression(pattern: pattern, options: options) {
                list.append(Rule(regex: regex, token: token, group: group))
            }
        }

        let doubleString = #""(?:[^"\\\n]|\\.)*""#
        let singleString = #"'(?:[^'\\\n]|\\.)*'"#
        let number = #"\b(?:0x[0-9A-Fa-f]+|\d+(?:\.\d+)?)\b"#

        switch family {
        case "markup":
            add(#"</?[A-Za-z][\w:.-]*"#, .tag)
            add(#"/?>"#, .tag)
            add(#"\s([A-Za-z_:@][\w:.-]*)(?=\s*=)"#, .attribute, group: 1)
            add(#""[^"]*"|'[^']*'"#, .string)
            add(#"<!--[\s\S]*?-->"#, .comment)
        case "css":
            add(#"([A-Za-z-]+)(?=\s*:)"#, .property, group: 1)
            add(#"#[0-9A-Fa-f]{3,8}\b"#, .number)
            add(#"\b\d+(?:\.\d+)?(?:px|em|rem|%|vh|vw|s|ms|deg|fr)?\b"#, .number)
            add(#"@[A-Za-z-]+"#, .keyword)
            add(doubleString + "|" + singleString, .string)
            add(#"/\*[\s\S]*?\*/"#, .comment)
        case "json":
            add(number, .number)
            add(#"\b(?:true|false|null)\b"#, .keyword)
            add(doubleString, .string)
            add(#""(?:[^"\\\n]|\\.)*"(?=\s*:)"#, .property)
        case "hash":
            let keywords = ["def", "class", "return", "if", "elif", "else", "for", "while", "in", "import", "from", "as", "with", "try", "except", "finally", "raise", "lambda", "pass", "break", "continue", "and", "or", "not", "is", "None", "True", "False", "yield", "global", "async", "await", "then", "fi", "do", "done", "case", "esac", "function", "echo", "export", "local", "end", "module", "require", "self", "true", "false", "null"]
            add(#"\b(?:"# + keywords.joined(separator: "|") + #")\b"#, .keyword)
            add(number, .number)
            add(doubleString + "|" + singleString, .string)
            add(#"#.*$"#, .comment, options: [.anchorsMatchLines])
        case "sql":
            let keywords = ["select", "from", "where", "insert", "into", "values", "update", "set", "delete", "create", "table", "drop", "alter", "add", "join", "left", "right", "inner", "outer", "on", "group", "by", "order", "having", "limit", "offset", "and", "or", "not", "null", "is", "as", "distinct", "primary", "key", "foreign", "references", "index", "default", "unique", "count", "sum", "avg", "min", "max", "union", "all"]
            add(#"\b(?:"# + keywords.joined(separator: "|") + #")\b"#, .keyword, options: [.caseInsensitive])
            add(number, .number)
            add(singleString + "|" + doubleString, .string)
            add(#"--.*$"#, .comment, options: [.anchorsMatchLines])
        default:
            let keywords = ["let", "var", "func", "class", "struct", "enum", "protocol", "extension", "import", "return", "if", "else", "for", "while", "repeat", "switch", "case", "default", "break", "continue", "in", "guard", "defer", "do", "try", "catch", "throw", "throws", "rethrows", "async", "await", "static", "private", "public", "internal", "fileprivate", "open", "final", "override", "init", "deinit", "self", "Self", "super", "nil", "true", "false", "some", "any", "where", "inout", "mutating", "lazy", "weak", "unowned", "function", "const", "new", "this", "typeof", "instanceof", "export", "from", "as", "interface", "type", "extends", "implements", "void", "null", "undefined", "package", "fun", "val", "when", "object", "int", "float", "double", "bool", "char", "string", "boolean", "long", "short", "byte", "protected", "using", "namespace", "fn", "impl", "trait", "pub", "use", "mut", "match", "crate", "go", "chan", "select", "defer", "yield", "delete", "of", "with", "debugger", "finally", "abstract", "sealed", "data", "companion", "echo", "foreach", "elseif", "endif"]
            add(#"\b[A-Z][A-Za-z0-9_]*\b"#, .type)
            add(#"\b(?:"# + keywords.joined(separator: "|") + #")\b"#, .keyword)
            add(#"@[A-Za-z_]\w*"#, .attribute)
            add(number, .number)
            add(doubleString + "|" + singleString + #"|`(?:[^`\\]|\\.)*`"#, .string)
            add(#"//.*$"#, .comment, options: [.anchorsMatchLines])
            add(#"/\*[\s\S]*?\*/"#, .comment)
        }

        ruleCache[family] = list
        return list
    }
}
