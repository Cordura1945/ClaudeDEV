import Foundation

// Claude Code's own headless protocol (`claude -p --input-format stream-json --output-format stream-json`):
// one JSON object per line in both directions. This is the same channel the official Agent SDK uses, so the chat
// never scrapes a terminal screen or types into one. Foundation only: it is unit tested without UIKit.

// MARK: - Items shown in the chat

struct CCToolCall: Equatable {
    enum Status: Equatable { case running, done, failed, denied }
    var id: String
    var name: String
    var inputJSON: String = ""
    var status: Status = .running
    var output: String = ""
    /// Filled from the input once it is complete.
    var summary: String = ""
    var path: String = ""
    var command: String = ""
    var oldText: String = ""
    var newText: String = ""
}

struct CCQuestion: Equatable, Identifiable {
    var id: String { question }
    let question: String
    let header: String
    let options: [String]
    let details: [String]
    let multiSelect: Bool
}

struct CCPermission: Equatable {
    enum Kind: Equatable { case tool, plan(String), questions([CCQuestion]) }
    enum State: Equatable { case pending, allowed, allowedAlways, denied, cancelled }
    let requestID: String
    let toolName: String
    let toolUseID: String?
    let title: String
    let detail: String
    let inputJSON: String
    let suggestionsJSON: String
    let kind: Kind
    var state: State = .pending
    var canAlwaysAllow: Bool { suggestionsJSON != "[]" && !suggestionsJSON.isEmpty }
}

struct CCUsage: Equatable {
    var inputTokens = 0
    var outputTokens = 0
    var costUSD: Double = 0
    var durationMs = 0
    var turns = 0
    var model = ""
}

struct CCNotice: Equatable {
    enum Level: Equatable { case info, warning, error, login }
    let level: Level
    let text: String
}

struct CCItem: Identifiable, Equatable {
    enum Body: Equatable {
        case user(text: String, images: [String], files: [String])
        case assistant(String)
        case thinking(String)
        case tool(CCToolCall)
        case permission(CCPermission)
        case notice(CCNotice)
        case usage(CCUsage)
    }
    let id: String
    var body: Body
}

// MARK: - Splitting the byte stream into lines

/// Collects bytes and hands back complete lines. Lines that are not JSON objects (a warning the CLI prints to its
/// standard output, an empty line) are returned too; the caller decides.
struct CCLineSplitter {
    private var buffer = Data()
    static let maxLine = 32 << 20
    private(set) var dropped = 0
    mutating func feed(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let nl = buffer.firstIndex(of: 10) {
            var line = buffer[buffer.startIndex..<nl]
            if line.last == 13 { line = line.dropLast() }
            if !line.isEmpty { lines.append(Data(line)) }
            buffer.removeSubrange(buffer.startIndex...nl)
        }
        if buffer.count > Self.maxLine { buffer.removeAll(); dropped += 1 }
        return lines
    }
}

// MARK: - What goes to Claude Code

enum CCOutgoing {
    struct Image { let mediaType: String; let base64: String }
    static func line(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]),
              var text = String(data: data, encoding: .utf8) else { return nil }
        // JSON never needs these raw; a terminal layer must never see a control byte from user text.
        text = text.replacingOccurrences(of: "\u{7f}", with: "\\u007f")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return text + "\n"
    }
    static func user(_ text: String, images: [Image] = [], session: String?) -> String? {
        var content: [[String: Any]] = images.map {
            ["type": "image", "source": ["type": "base64", "media_type": $0.mediaType, "data": $0.base64]]
        }
        if !text.isEmpty || content.isEmpty { content.append(["type": "text", "text": text]) }
        return line(["type": "user", "message": ["role": "user", "content": content],
                     "parent_tool_use_id": NSNull(), "session_id": session ?? ""])
    }
    static func control(_ id: String, _ request: [String: Any]) -> String? {
        line(["type": "control_request", "request_id": id, "request": request])
    }
    static func allow(_ requestID: String, inputJSON: String, updatedInput: [String: Any]? = nil, suggestionsJSON: String? = nil) -> String? {
        let input = updatedInput ?? (CCJSON.object(inputJSON) ?? [:])
        var answer: [String: Any] = ["behavior": "allow", "updatedInput": input]
        if let s = suggestionsJSON, let list = CCJSON.parse(s) as? [Any], !list.isEmpty { answer["updatedPermissions"] = list }
        return line(["type": "control_response", "response": ["subtype": "success", "request_id": requestID, "response": answer]])
    }
    static func deny(_ requestID: String, message: String, interrupt: Bool = false) -> String? {
        line(["type": "control_response", "response": ["subtype": "success", "request_id": requestID,
              "response": ["behavior": "deny", "message": message, "interrupt": interrupt]]])
    }
    static func unsupported(_ requestID: String, _ subtype: String) -> String? {
        line(["type": "control_response", "response": ["subtype": "error", "request_id": requestID,
              "error": "ClaudeDEV unterstützt \(subtype) nicht"]])
    }
}

enum CCJSON {
    static func parse(_ s: String) -> Any? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])
    }
    static func object(_ s: String) -> [String: Any]? { parse(s) as? [String: Any] }
    static func string(_ v: Any?) -> String {
        guard let v, !(v is NSNull), JSONSerialization.isValidJSONObject(v) || v is String || v is NSNumber else { return "" }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        guard let d = try? JSONSerialization.data(withJSONObject: v, options: [.withoutEscapingSlashes, .sortedKeys]) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    static func pretty(_ s: String) -> String {
        guard let v = parse(s), JSONSerialization.isValidJSONObject(v),
              let d = try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]) else { return s }
        return String(decoding: d, as: UTF8.self)
    }
    static func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
}

// MARK: - Folding the stream into chat items

/// Turns Claude Code's messages (live stream or a saved .jsonl transcript, which have the same shape) into chat items.
final class CCReducer {
    enum Event: Equatable {
        case sessionStarted(String)
        case turnFinished(success: Bool)
        case permissionAsked
        case modelChanged(String)
        case models([String: String])
        case permissionModeChanged(String)
    }
    private(set) var items: [CCItem] = []
    private(set) var sessionID: String?
    private(set) var model = ""
    private(set) var permissionMode = ""
    private(set) var slashCommands: [String] = []
    private(set) var busy = false
    private(set) var retrying = ""
    private var index: [String: Int] = [:]
    private var counter = 0
    /// Live blocks of the message being streamed: block index → item id.
    private var liveBlocks: [Int: String] = [:]
    private var liveMessage: String?
    private var streamedMessages = Set<String>()
    private var toolJSON: [String: String] = [:]
    /// Control requests we sent, so their answers can be understood.
    private var pending: [String: String] = [:]

    init() {}

    private func nextID(_ prefix: String) -> String { counter += 1; return "\(prefix)-\(counter)" }
    private func append(_ body: CCItem.Body, id: String? = nil) -> String {
        let key = id ?? nextID("i")
        if let at = index[key] { items[at].body = body; return key }
        index[key] = items.count
        items.append(CCItem(id: key, body: body))
        return key
    }
    private func update(_ id: String, _ change: (inout CCItem.Body) -> Void) {
        guard let at = index[id] else { return }
        change(&items[at].body)
    }
    /// Shows a saved session's items before it is continued.
    func restore(_ saved: [CCItem]) {
        for item in saved { _ = append(item.body, id: "saved-" + item.id) }
    }
    func reset() {
        items = []; index = [:]; liveBlocks = [:]; liveMessage = nil; streamedMessages = []; toolJSON = [:]; busy = false; retrying = ""
    }

    // Things the app itself adds.
    func addUser(_ text: String, images: [String], files: [String]) {
        _ = append(.user(text: text, images: images, files: files))
        busy = true
        retrying = ""
    }
    func addNotice(_ level: CCNotice.Level, _ text: String) { _ = append(.notice(CCNotice(level: level, text: text))) }
    func expect(_ requestID: String, _ subtype: String) { pending[requestID] = subtype }
    func setBusy(_ value: Bool) { busy = value; if !value { finishRunningTools(as: .failed) } }
    func resolvePermission(_ requestID: String, _ state: CCPermission.State) {
        for i in items.indices {
            if case .permission(var p) = items[i].body, p.requestID == requestID {
                p.state = state
                items[i].body = .permission(p)
                if state == .denied || state == .cancelled, let tool = p.toolUseID { markTool(tool, .denied) }
            }
        }
    }
    var pendingPermission: CCPermission? {
        for item in items.reversed() { if case .permission(let p) = item.body, p.state == .pending { return p } }
        return nil
    }

    // MARK: ingest

    @discardableResult
    func ingest(line: Data) -> [Event] {
        guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return [] }
        return ingest(obj)
    }

    @discardableResult
    func ingest(_ obj: [String: Any]) -> [Event] {
        guard let type = obj["type"] as? String else { return [] }
        // Messages of subagents (Task) have a parent: the Task card stands for them.
        if let parent = obj["parent_tool_use_id"] as? String, !parent.isEmpty { return [] }
        if obj["isSidechain"] as? Bool == true { return [] }
        var events: [Event] = []
        if let sid = obj["session_id"] as? String ?? obj["sessionId"] as? String, !sid.isEmpty, sid != sessionID {
            sessionID = sid
            events.append(.sessionStarted(sid))
        }
        switch type {
        case "system": events += system(obj)
        case "stream_event": if let e = obj["event"] as? [String: Any] { stream(e) }
        case "assistant": assistant(obj)
        case "user": user(obj)
        case "result": events += result(obj)
        case "control_request": if let e = controlRequest(obj) { events.append(e) }
        case "control_response": events += controlResponse(obj)
        case "control_cancel_request":
            if let id = obj["request_id"] as? String { resolvePermission(id, .cancelled) }
        default: break
        }
        return events
    }

    private func system(_ obj: [String: Any]) -> [Event] {
        var events: [Event] = []
        switch obj["subtype"] as? String {
        case "init":
            if let m = obj["model"] as? String, !m.isEmpty, m != model { model = m; events.append(.modelChanged(m)) }
            if let p = obj["permissionMode"] as? String, p != permissionMode { permissionMode = p; events.append(.permissionModeChanged(p)) }
            if let c = obj["slash_commands"] as? [String] { slashCommands = c }
        case "api_retry":
            let attempt = CCJSON.int(obj["attempt"]), most = CCJSON.int(obj["max_retries"])
            retrying = most > 0 ? "Verbindung wird erneut versucht (\(attempt)/\(most)) …" : "Verbindung wird erneut versucht …"
        case "compact_boundary":
            addNotice(.info, "Die bisherige Unterhaltung wurde zusammengefasst.")
        case "informational":
            if let text = obj["content"] as? String, !text.isEmpty { addNotice(.info, Self.plain(text)) }
        case "local_command":
            if let text = obj["content"] as? String, !text.isEmpty { addNotice(.info, Self.plain(text)) }
        default: break
        }
        return events
    }

    private func stream(_ e: [String: Any]) {
        switch e["type"] as? String {
        case "message_start":
            liveBlocks = [:]
            liveMessage = (e["message"] as? [String: Any])?["id"] as? String
            if let id = liveMessage { streamedMessages.insert(id) }
            retrying = ""
        case "content_block_start":
            guard let block = e["content_block"] as? [String: Any] else { return }
            let i = CCJSON.int(e["index"])
            switch block["type"] as? String {
            case "text": liveBlocks[i] = append(.assistant(block["text"] as? String ?? ""))
            case "thinking": liveBlocks[i] = append(.thinking(block["thinking"] as? String ?? ""))
            case "tool_use", "server_tool_use":
                guard let id = block["id"] as? String else { return }
                liveBlocks[i] = id
                toolJSON[id] = ""
                _ = append(.tool(CCToolCall(id: id, name: block["name"] as? String ?? "Werkzeug")), id: id)
            default: break
            }
        case "content_block_delta":
            guard let delta = e["delta"] as? [String: Any], let id = liveBlocks[CCJSON.int(e["index"])] else { return }
            switch delta["type"] as? String {
            case "text_delta":
                let t = delta["text"] as? String ?? ""
                update(id) { if case .assistant(let s) = $0 { $0 = .assistant(s + t) } }
            case "thinking_delta":
                let t = delta["thinking"] as? String ?? ""
                update(id) { if case .thinking(let s) = $0 { $0 = .thinking(s + t) } }
            case "input_json_delta":
                toolJSON[id, default: ""] += delta["partial_json"] as? String ?? ""
            default: break
            }
        case "content_block_stop":
            let i = CCJSON.int(e["index"])
            if let id = liveBlocks[i], let json = toolJSON[id], !json.isEmpty { setToolInput(id, json) }
        case "message_stop":
            liveBlocks = [:]
        default: break
        }
    }

    private func assistant(_ obj: [String: Any]) {
        guard let message = obj["message"] as? [String: Any] else { return }
        let messageID = message["id"] as? String ?? ""
        let streamed = !messageID.isEmpty && streamedMessages.contains(messageID)
        let uuid = obj["uuid"] as? String
        if let m = message["model"] as? String, !m.isEmpty, m != "<synthetic>" { model = m }
        let blocks = Self.blocks(message["content"])
        for (n, block) in blocks.enumerated() {
            switch block["type"] as? String {
            case "text":
                guard !streamed else { continue }
                let text = block["text"] as? String ?? ""
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let key = uuid.map { "\($0)-\(n)" }
                if obj["isApiErrorMessage"] as? Bool == true || message["model"] as? String == "<synthetic>" && Self.looksLikeLoginError(text) {
                    _ = append(.notice(CCNotice(level: Self.looksLikeLoginError(text) ? .login : .error, text: text)), id: key)
                } else {
                    _ = append(.assistant(text), id: key)
                }
            case "thinking":
                guard !streamed else { continue }
                let text = block["thinking"] as? String ?? ""
                if !text.isEmpty { _ = append(.thinking(text), id: uuid.map { "\($0)-\(n)" }) }
            case "tool_use", "server_tool_use":
                guard let id = block["id"] as? String else { continue }
                if index[id] == nil { _ = append(.tool(CCToolCall(id: id, name: block["name"] as? String ?? "Werkzeug")), id: id) }
                setToolInput(id, CCJSON.string(block["input"]))
            default: break
            }
        }
    }

    private func user(_ obj: [String: Any]) {
        guard let message = obj["message"] as? [String: Any] else { return }
        let meta = obj["isMeta"] as? Bool == true
        let uuid = obj["uuid"] as? String
        var texts: [String] = [], images = 0
        for block in Self.blocks(message["content"]) {
            switch block["type"] as? String {
            case "tool_result":
                guard let id = block["tool_use_id"] as? String else { continue }
                let output = Self.resultText(block["content"])
                let failed = block["is_error"] as? Bool == true
                update(id) {
                    guard case .tool(var t) = $0 else { return }
                    t.output = String(output.prefix(20_000))
                    if t.status == .running { t.status = failed ? (output.contains("denied") || output.contains("rejected") ? .denied : .failed) : .done }
                    $0 = .tool(t)
                }
            case "text":
                texts.append(block["text"] as? String ?? "")
            case "image":
                images += 1
            default: break
            }
        }
        // User text in a transcript (the live stream does not echo what the app sent).
        guard !meta, !texts.isEmpty || images > 0 else { return }
        let text = texts.joined(separator: "\n")
        if text.hasPrefix("[Request interrupted by user") { addNotice(.info, "Abgebrochen."); return }
        if let cmd = Self.command(text) { addNotice(.info, cmd); return }
        if text.hasPrefix("<local-command-") || text.hasPrefix("<system-reminder>") || text.hasPrefix("<bash-") || text.hasPrefix("Caveat: ") { return }
        let parts = Self.splitAttachments(text)
        _ = append(.user(text: parts.text, images: Array(repeating: "", count: images), files: parts.files), id: uuid)
    }

    private func result(_ obj: [String: Any]) -> [Event] {
        let isError = obj["is_error"] as? Bool == true || (obj["subtype"] as? String ?? "success") != "success"
        busy = false
        retrying = ""
        finishRunningTools(as: isError ? .failed : .done)
        let text = obj["result"] as? String ?? ""
        if isError {
            let subtype = obj["subtype"] as? String ?? ""
            if subtype == "error_max_turns" { addNotice(.warning, "Die Höchstzahl an Arbeitsschritten wurde erreicht. Schreib „Weiter“, um fortzufahren.") }
            else if !text.isEmpty, !lastNoticeOrAnswer(equals: text) {
                addNotice(Self.looksLikeLoginError(text) ? .login : .error, text)
            } else if text.isEmpty && subtype == "error_during_execution" && !lastIsNotice {
                addNotice(.info, "Abgebrochen.")
            }
        }
        var usage = CCUsage()
        if let u = obj["usage"] as? [String: Any] {
            usage.inputTokens = CCJSON.int(u["input_tokens"]) + CCJSON.int(u["cache_creation_input_tokens"]) + CCJSON.int(u["cache_read_input_tokens"])
            usage.outputTokens = CCJSON.int(u["output_tokens"])
        }
        usage.costUSD = (obj["total_cost_usd"] as? NSNumber)?.doubleValue ?? 0
        usage.durationMs = CCJSON.int(obj["duration_ms"])
        usage.turns = CCJSON.int(obj["num_turns"])
        usage.model = model
        if usage.outputTokens > 0 || usage.costUSD > 0 { _ = append(.usage(usage)) }
        return [.turnFinished(success: !isError)]
    }

    private func controlRequest(_ obj: [String: Any]) -> Event? {
        guard let id = obj["request_id"] as? String, let req = obj["request"] as? [String: Any],
              req["subtype"] as? String == "can_use_tool" else { return nil }
        let tool = req["tool_name"] as? String ?? "Werkzeug"
        let input = req["input"] as? [String: Any] ?? [:]
        let inputJSON = CCJSON.string(input)
        let toolUse = req["tool_use_id"] as? String
        let kind: CCPermission.Kind
        switch tool {
        case "ExitPlanMode": kind = .plan(input["plan"] as? String ?? "")
        case "AskUserQuestion": kind = .questions(Self.questions(input))
        default: kind = .tool
        }
        let described = Self.describe(tool: tool, input: input)
        let title = (req["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? described.title
        var detail = described.detail
        if let reason = req["decision_reason"] as? String, !reason.isEmpty, case .tool = kind { detail += detail.isEmpty ? reason : "\n\n" + reason }
        let p = CCPermission(requestID: id, toolName: tool, toolUseID: toolUse, title: title, detail: detail,
                             inputJSON: inputJSON.isEmpty ? "{}" : inputJSON,
                             suggestionsJSON: CCJSON.string(req["permission_suggestions"] ?? []), kind: kind)
        _ = append(.permission(p), id: "perm-" + id)
        return .permissionAsked
    }

    private func controlResponse(_ obj: [String: Any]) -> [Event] {
        guard let r = obj["response"] as? [String: Any], let id = r["request_id"] as? String,
              let subtype = pending.removeValue(forKey: id) else { return [] }
        let body = r["response"] as? [String: Any] ?? [:]
        if r["subtype"] as? String == "error" {
            let message = r["error"] as? String ?? "unbekannter Fehler"
            if subtype != "initialize" { addNotice(.warning, "Claude Code hat abgelehnt: \(message)") }
            return []
        }
        switch subtype {
        case "set_model":
            if let m = body["model"] as? String { model = m; return [.modelChanged(m)] }
        case "set_permission_mode":
            if let m = body["mode"] as? String { permissionMode = m; return [.permissionModeChanged(m)] }
        case "initialize":
            var events: [Event] = []
            if let list = body["models"] as? [[String: Any]] {
                var models: [String: String] = [:]
                for m in list { if let v = m["value"] as? String { models[v] = m["displayName"] as? String ?? v } }
                if !models.isEmpty { events.append(.models(models)) }
            }
            if let commands = body["commands"] as? [[String: Any]] { slashCommands = commands.compactMap { $0["name"] as? String } }
            return events
        default: break
        }
        return []
    }

    // MARK: helpers

    private var lastIsNotice: Bool { if case .notice = items.last?.body { return true }; return false }
    private func lastNoticeOrAnswer(equals text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for item in items.suffix(3) {
            switch item.body {
            case .notice(let n) where n.text.trimmingCharacters(in: .whitespacesAndNewlines) == t: return true
            case .assistant(let s) where s.trimmingCharacters(in: .whitespacesAndNewlines) == t: return true
            default: continue
            }
        }
        return false
    }
    private func markTool(_ id: String, _ status: CCToolCall.Status) {
        update(id) { if case .tool(var t) = $0, t.status == .running { t.status = status; $0 = .tool(t) } }
    }
    private func finishRunningTools(as status: CCToolCall.Status) {
        for i in items.indices { if case .tool(var t) = items[i].body, t.status == .running { t.status = status; items[i].body = .tool(t) } }
    }
    private func setToolInput(_ id: String, _ json: String) {
        update(id) {
            guard case .tool(var t) = $0 else { return }
            t.inputJSON = json
            let input = CCJSON.object(json) ?? [:]
            let d = Self.describe(tool: t.name, input: input)
            t.summary = d.title
            t.path = input["file_path"] as? String ?? input["notebook_path"] as? String ?? input["path"] as? String ?? ""
            t.command = input["command"] as? String ?? ""
            if t.name == "Edit" || t.name == "MultiEdit" {
                if let edits = input["edits"] as? [[String: Any]] {
                    t.oldText = edits.compactMap { $0["old_string"] as? String }.joined(separator: "\n⋯\n")
                    t.newText = edits.compactMap { $0["new_string"] as? String }.joined(separator: "\n⋯\n")
                } else {
                    t.oldText = input["old_string"] as? String ?? ""
                    t.newText = input["new_string"] as? String ?? ""
                }
            } else if t.name == "Write" {
                t.newText = String((input["content"] as? String ?? "").prefix(30_000))
            }
            $0 = .tool(t)
        }
    }

    static func blocks(_ content: Any?) -> [[String: Any]] {
        if let list = content as? [[String: Any]] { return list }
        if let s = content as? String { return [["type": "text", "text": s]] }
        return []
    }
    static func resultText(_ content: Any?) -> String {
        if let s = content as? String { return s }
        if let list = content as? [[String: Any]] {
            return list.map { b in
                if b["type"] as? String == "text" { return b["text"] as? String ?? "" }
                if b["type"] as? String == "image" { return "[Bild]" }
                return ""
            }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return ""
    }
    static func looksLikeLoginError(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("/login") || t.contains("invalid api key") || t.contains("not logged in") || t.contains("oauth token")
            || t.contains("authentication_error") || t.contains("please log in")
    }
    /// "<command-name>/clear</command-name>…" in a transcript: shown as a small line.
    static func command(_ text: String) -> String? {
        guard text.hasPrefix("<command-name>"), let end = text.range(of: "</command-name>") else { return nil }
        let name = text[text.index(text.startIndex, offsetBy: 14)..<end.lowerBound].trimmingCharacters(in: .whitespaces)
        switch name {
        case "/clear", "clear": return "Neuer Chat begonnen."
        case "/compact", "compact": return "Unterhaltung zusammengefasst."
        case "/model", "model": return "Modell geändert."
        default: return "Befehl \(name)"
        }
    }
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]{1,40}>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\u001B\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static let attachmentMarker = "\n\nAnhänge (lokale Dateipfade, bei Bedarf lesen):\n"
    static func splitAttachments(_ text: String) -> (text: String, files: [String]) {
        guard let r = text.range(of: attachmentMarker) else { return (text, []) }
        let files = text[r.upperBound...].split(separator: "\n").map(String.init).filter { $0.hasPrefix("/") }
        return (String(text[..<r.lowerBound]), files)
    }
    static func questions(_ input: [String: Any]) -> [CCQuestion] {
        (input["questions"] as? [[String: Any]] ?? []).compactMap { q in
            guard let text = q["question"] as? String else { return nil }
            let options = q["options"] as? [[String: Any]] ?? []
            return CCQuestion(question: text, header: q["header"] as? String ?? "",
                              options: options.compactMap { $0["label"] as? String },
                              details: options.map { $0["description"] as? String ?? "" },
                              multiSelect: q["multiSelect"] as? Bool == true)
        }
    }
    static func file(_ path: String) -> String { path.isEmpty ? "" : (path as NSString).lastPathComponent }
    /// A short German line for a tool call, and what to show under it.
    static func describe(tool: String, input: [String: Any]) -> (title: String, detail: String) {
        let path = input["file_path"] as? String ?? input["notebook_path"] as? String ?? ""
        switch tool {
        case "Bash":
            let d = input["description"] as? String ?? ""
            return (d.isEmpty ? "Befehl ausführen" : d, input["command"] as? String ?? "")
        case "Read": return ("\(file(path)) lesen", path)
        case "Write": return ("\(file(path)) schreiben", path)
        case "Edit", "MultiEdit": return ("\(file(path)) bearbeiten", path)
        case "NotebookEdit": return ("Notebook \(file(path)) bearbeiten", path)
        case "Glob": return ("Dateien suchen", input["pattern"] as? String ?? "")
        case "Grep": return ("Im Code suchen", input["pattern"] as? String ?? "")
        case "LS": return ("Ordner ansehen", input["path"] as? String ?? "")
        case "WebFetch": return ("Webseite lesen", input["url"] as? String ?? "")
        case "WebSearch": return ("Im Web suchen", input["query"] as? String ?? "")
        case "Task", "Agent": return (input["description"] as? String ?? "Teilaufgabe", input["prompt"] as? String ?? "")
        case "TodoWrite": return ("Aufgabenliste aktualisieren", Self.todos(input))
        case "ExitPlanMode": return ("Plan zur Freigabe", input["plan"] as? String ?? "")
        case "AskUserQuestion": return ("Rückfrage", "")
        case "BashOutput": return ("Ausgabe abrufen", "")
        case "KillShell", "KillBash": return ("Hintergrundbefehl beenden", "")
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.split(separator: "_", omittingEmptySubsequences: true)
                let name = parts.count >= 3 ? parts[2...].joined(separator: "_") : tool
                return (name.replacingOccurrences(of: "_", with: " "), CCJSON.pretty(CCJSON.string(input)))
            }
            return (tool, CCJSON.pretty(CCJSON.string(input)))
        }
    }
    static func todos(_ input: [String: Any]) -> String {
        (input["todos"] as? [[String: Any]] ?? []).map { t in
            let mark: String
            switch t["status"] as? String { case "completed": mark = "✓"; case "in_progress": mark = "▸"; default: mark = "○" }
            return "\(mark) \(t["content"] as? String ?? "")"
        }.joined(separator: "\n")
    }
}

// MARK: - Saved sessions

enum CCTranscript {
    static let maxBytes = 4_000_000
    static func inside(_ file: URL, root: URL) -> Bool {
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        let child = file.resolvingSymlinksInPath().standardizedFileURL.path
        return child.hasPrefix(base + "/")
    }
    /// The newest part of a transcript, folded into chat items.
    static func load(_ file: URL, root: URL) throws -> CCReducer {
        guard file.isFileURL, file.pathExtension == "jsonl", inside(file, root: root) else { throw CocoaError(.fileReadNoPermission) }
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        let offset = end > UInt64(maxBytes) ? end - UInt64(maxBytes) : 0
        try handle.seek(toOffset: offset)
        var data = try handle.read(upToCount: maxBytes) ?? Data()
        if offset > 0, let nl = data.firstIndex(of: 10) { data = Data(data[data.index(after: nl)...]) }
        let reducer = CCReducer()
        for line in data.split(separator: 10) { reducer.ingest(line: Data(line)) }
        reducer.setBusy(false)
        return reducer
    }
    /// First real user line, for the list (reads only the start of the file).
    static func title(_ file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 256_000)) ?? Data()
        for line in data.split(separator: 10) {
            guard let row = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if row["type"] as? String == "summary", let s = row["summary"] as? String, !s.isEmpty { return s }
            guard row["type"] as? String == "user", row["isMeta"] as? Bool != true, row["isSidechain"] as? Bool != true,
                  let m = row["message"] as? [String: Any] else { continue }
            for b in CCReducer.blocks(m["content"]) where b["type"] as? String == "text" {
                let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty || t.hasPrefix("<") || t.hasPrefix("Caveat:") || t.hasPrefix("[Request interrupted") { continue }
                let clean = CCReducer.splitAttachments(t).text
                return String(clean.prefix(90)).replacingOccurrences(of: "\n", with: " ")
            }
        }
        return nil
    }
}
