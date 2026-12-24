import Foundation

/// Zeilenweiser Vergleich zweier Texte (für die rot/grün-Ansicht).
enum DiffLine: Equatable {
    case same(String)
    case added(String)
    case removed(String)
}

struct DiffResult {
    let lines: [DiffLine]
    let added: Int
    let removed: Int
    let simplified: Bool

    var isUnchanged: Bool { added == 0 && removed == 0 }
}

enum DiffEngine {
    /// Zuletzt berechnete Vergleiche: SwiftUI fragt beim Zeichnen mehrmals nach demselben (nur vom Hauptthread aus).
    private static var cache: [Int: DiffResult] = [:]
    static func cached(old: String, new: String) -> DiffResult {
        var hasher = Hasher()
        hasher.combine(old)
        hasher.combine(new)
        let key = hasher.finalize()
        if let hit = cache[key] { return hit }
        let result = diff(old: old, new: new)
        if cache.count > 80 { cache.removeAll() }
        cache[key] = result
        return result
    }

    static func diff(old: String, new: String) -> DiffResult {
        // Kein Text hat keine Zeile (nicht eine leere), sonst zeigt eine neue Datei „−1“.
        var a = old.isEmpty ? [] : old.components(separatedBy: "\n")
        var b = new.isEmpty ? [] : new.components(separatedBy: "\n")
        // Der Umbruch am Dateiende ist keine eigene Zeile – außer genau er macht den Unterschied.
        let closedA = a.isEmpty || a.last == "", closedB = b.isEmpty || b.last == ""
        if closedA && closedB {
            if !a.isEmpty { a.removeLast() }
            if !b.isEmpty { b.removeLast() }
        }

        // Gleicher Anfang und gleiches Ende werden vorab abgeschnitten – das spart viel Rechenzeit.
        var start = 0
        while start < a.count && start < b.count && a[start] == b[start] {
            start += 1
        }
        var endA = a.count
        var endB = b.count
        while endA > start && endB > start && a[endA - 1] == b[endB - 1] {
            endA -= 1
            endB -= 1
        }

        let midA = Array(a[start..<endA])
        let midB = Array(b[start..<endB])

        var middle: [DiffLine]
        var simplified = false
        if midA.count * midB.count > 3_000_000 {
            middle = midA.map { DiffLine.removed($0) } + midB.map { DiffLine.added($0) }
            simplified = true
        } else {
            middle = lcsDiff(midA, midB)
        }

        var lines: [DiffLine] = a[0..<start].map { DiffLine.same($0) }
        lines.append(contentsOf: middle)
        lines.append(contentsOf: a[endA..<a.count].map { DiffLine.same($0) })

        var added = 0
        var removed = 0
        for line in lines {
            switch line {
            case .added: added += 1
            case .removed: removed += 1
            case .same: break
            }
        }
        return DiffResult(lines: lines, added: added, removed: removed, simplified: simplified)
    }

    private static func lcsDiff(_ a: [String], _ b: [String]) -> [DiffLine] {
        let n = a.count
        let m = b.count
        if n == 0 { return b.map { .added($0) } }
        if m == 0 { return a.map { .removed($0) } }

        // table[i][j] = Länge der längsten gemeinsamen Folge von a[i...] und b[j...]
        let width = m + 1
        var table = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        var i = n - 1
        while i >= 0 {
            var j = m - 1
            while j >= 0 {
                if a[i] == b[j] {
                    table[i * width + j] = table[(i + 1) * width + j + 1] + 1
                } else {
                    table[i * width + j] = max(table[(i + 1) * width + j], table[i * width + j + 1])
                }
                j -= 1
            }
            i -= 1
        }

        var result: [DiffLine] = []
        result.reserveCapacity(n + m)
        var x = 0
        var y = 0
        while x < n && y < m {
            if a[x] == b[y] {
                result.append(.same(a[x]))
                x += 1
                y += 1
            } else if table[(x + 1) * width + y] >= table[x * width + y + 1] {
                result.append(.removed(a[x]))
                x += 1
            } else {
                result.append(.added(b[y]))
                y += 1
            }
        }
        while x < n {
            result.append(.removed(a[x]))
            x += 1
        }
        while y < m {
            result.append(.added(b[y]))
            y += 1
        }
        return result
    }
}
