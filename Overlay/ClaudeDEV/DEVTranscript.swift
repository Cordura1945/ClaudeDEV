import Foundation

struct DEVEntry: Identifiable, Equatable {
    enum Kind: String { case user, assistant, tool, result }
    let id: String
    let kind: Kind
    let text: String
}

enum DEVTranscript {
    // Limit both the bytes and UI rows. Never expose private reasoning blocks.
    static let maxBytes = 2_000_000
    static func inside(_ file: URL, root: URL) -> Bool {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        let child = file.resolvingSymlinksInPath().standardizedFileURL.path
        return child.hasPrefix(base + "/")
    }
    static func read(_ file: URL, root: URL) throws -> [DEVEntry] {
        guard file.isFileURL, file.pathExtension == "jsonl", inside(file, root: root) else {
            throw CocoaError(.fileReadNoPermission)
        }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey])
        guard info.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        let offset = end > UInt64(maxBytes) ? end - UInt64(maxBytes) : 0
        try handle.seek(toOffset: offset)
        var data = try handle.read(upToCount: maxBytes) ?? Data()
        if offset > 0 {
            guard let newline = data.firstIndex(of: 10) else { return [] }
            data = Data(data.suffix(from: data.index(after: newline)))
        }
        return parse(data)
    }
    static func parse(_ data: Data) -> [DEVEntry] {
        var entries: [DEVEntry] = []
        var seen = Set<String>()
        for (index, line) in data.split(separator: 10).enumerated() {
            guard let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  row["isSidechain"] as? Bool != true,
                  let role = row["type"] as? String, ["user", "assistant"].contains(role),
                  let message = row["message"] as? [String: Any] else { continue }
            let uid = row["uuid"] as? String ?? "line-\(index)"
            let content = message["content"]
            let blocks = content as? [[String: Any]] ?? (content as? String).map { [["type": "text", "text": $0]] } ?? []
            for (i, block) in blocks.enumerated() {
                let key = "\(uid)-\(i)"
                guard seen.insert(key).inserted else { continue }
                let kind: DEVEntry.Kind
                let value: String
                switch block["type"] as? String {
                case "text":
                    kind = role == "user" ? .user : .assistant
                    value = block["text"] as? String ?? ""
                    // CLI control wrappers are not user messages.
                    if value.hasPrefix("<local-command-") || value.hasPrefix("<command-name>") || value.hasPrefix("<system-reminder>") { continue }
                case "tool_use":
                    kind = .tool
                    value = block["name"] as? String ?? "Werkzeug"
                case "tool_result":
                    kind = .result
                    value = block["is_error"] as? Bool == true ? "Werkzeug meldet einen Fehler" : "Werkzeugantwort erhalten"
                default: continue
                }
                if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    entries.append(DEVEntry(id: key, kind: kind, text: String(value.prefix(40_000))))
                }
            }
        }
        return Array(entries.suffix(300))
    }
}
