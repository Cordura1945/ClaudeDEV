import Foundation

// Tests for everything that needs only Foundation: protocol, Markdown parser, diff. Run: sh tests/run.sh
var failures = 0
func check(_ ok: Bool, _ message: String, line: Int = #line) {
    if !ok { failures += 1; print("FAIL line \(line): \(message)") }
}
func feed(_ r: CCReducer, _ json: String) -> [CCReducer.Event] { r.ingest(line: Data(json.utf8)) }

// 1. Line splitting across chunk borders, CRLF and empty lines.
var splitter = CCLineSplitter()
var lines = splitter.feed(Data("{\"a\":1}\r\n{\"b\"".utf8))
check(lines.count == 1 && String(decoding: lines[0], as: UTF8.self) == "{\"a\":1}", "first line")
lines = splitter.feed(Data(":2}\n\n".utf8))
check(lines.count == 1 && String(decoding: lines[0], as: UTF8.self) == "{\"b\":2}", "joined line")

// 2. Outgoing lines: one line, valid JSON, control bytes escaped.
let out = CCOutgoing.user("Hallo\nWelt \u{7f} \"x\" / ü", images: [.init(mediaType: "image/jpeg", base64: "AAAA")], session: "s1")!
check(out.hasSuffix("\n") && out.dropLast().contains("\n") == false, "single line")
check(!out.contains("\u{7f}"), "DEL escaped")
let back = CCJSON.object(String(out.dropLast()))!
let content = (back["message"] as! [String: Any])["content"] as! [[String: Any]]
check(content.count == 2 && content[0]["type"] as? String == "image" && content[1]["text"] as? String == "Hallo\nWelt \u{7f} \"x\" / ü", "user content roundtrip")
check(back["session_id"] as? String == "s1", "session id")

// 3. A live turn: init, streamed text, a tool with streamed input, its result, final result.
let r = CCReducer()
var ev = feed(r, #"{"type":"system","subtype":"init","session_id":"11111111-1111-1111-1111-111111111111","model":"claude-opus-x","permissionMode":"default","slash_commands":["clear","compact"]}"#)
check(ev.contains(.sessionStarted("11111111-1111-1111-1111-111111111111")) && ev.contains(.modelChanged("claude-opus-x")), "init events")
r.addUser("Bau mir was", images: [], files: [])
check(r.busy, "busy after send")
_ = feed(r, #"{"type":"stream_event","event":{"type":"message_start","message":{"id":"msg_1"}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Ich "}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lese."}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"Read","input":{}}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"file_path\":\"/p/a."}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"swift\"}"}},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"stream_event","event":{"type":"content_block_stop","index":1},"parent_tool_use_id":null}"#)
// The full assistant message repeats what was streamed: no duplicate text.
_ = feed(r, #"{"type":"assistant","message":{"id":"msg_1","model":"claude-opus-x","content":[{"type":"text","text":"Ich lese."}]},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"assistant","message":{"id":"msg_1","model":"claude-opus-x","content":[{"type":"tool_use","id":"toolu_1","name":"Read","input":{"file_path":"/p/a.swift"}}]},"parent_tool_use_id":null}"#)
_ = feed(r, #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"import UIKit"}]},"parent_tool_use_id":null}"#)
// A subagent's message is not shown.
_ = feed(r, #"{"type":"assistant","message":{"id":"msg_sub","content":[{"type":"text","text":"intern"}]},"parent_tool_use_id":"toolu_task"}"#)
ev = feed(r, #"{"type":"result","subtype":"success","is_error":false,"result":"Ich lese.","duration_ms":4200,"num_turns":2,"total_cost_usd":0.0123,"usage":{"input_tokens":10,"cache_read_input_tokens":90,"output_tokens":50},"session_id":"11111111-1111-1111-1111-111111111111"}"#)
check(ev.contains(.turnFinished(success: true)), "turn finished")
check(!r.busy, "idle after result")
let texts = r.items.compactMap { item -> String? in if case .assistant(let t) = item.body { return t } else { return nil } }
check(texts == ["Ich lese."], "streamed text once: \(texts)")
let tools = r.items.compactMap { item -> CCToolCall? in if case .tool(let t) = item.body { return t } else { return nil } }
check(tools.count == 1 && tools[0].status == .done && tools[0].path == "/p/a.swift" && tools[0].output == "import UIKit" && tools[0].summary == "a.swift lesen", "tool: \(tools)")
let usage = r.items.compactMap { item -> CCUsage? in if case .usage(let u) = item.body { return u } else { return nil } }
check(usage.count == 1 && usage[0].inputTokens == 100 && usage[0].outputTokens == 50 && usage[0].durationMs == 4200, "usage")
check(!r.items.contains { item in if case .assistant(let t) = item.body { return t == "intern" } else { return false } }, "subagent hidden")

// 4. Permission request, answer encoding, cancel.
ev = feed(r, #"{"type":"control_request","request_id":"req-9","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"rm -rf build","description":"Build-Ordner löschen"},"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash"}],"behavior":"allow","destination":"session"}],"tool_use_id":"toolu_2"}}"#)
check(ev == [.permissionAsked], "permission event")
let p = r.pendingPermission
check(p?.title == "Build-Ordner löschen" && p?.detail == "rm -rf build" && p?.canAlwaysAllow == true, "permission fields")
let allow = CCJSON.object(String(CCOutgoing.allow("req-9", inputJSON: p!.inputJSON, suggestionsJSON: p!.suggestionsJSON)!.dropLast()))!
let ar = (allow["response"] as! [String: Any])
let inner = ar["response"] as! [String: Any]
check(allow["type"] as? String == "control_response" && ar["request_id"] as? String == "req-9" && inner["behavior"] as? String == "allow"
      && (inner["updatedInput"] as? [String: Any])?["command"] as? String == "rm -rf build" && (inner["updatedPermissions"] as? [Any])?.count == 1, "allow encoding")
let deny = CCJSON.object(String(CCOutgoing.deny("req-9", message: "nein")!.dropLast()))!
check(((deny["response"] as! [String: Any])["response"] as! [String: Any])["behavior"] as? String == "deny", "deny encoding")
r.resolvePermission("req-9", .allowed)
check(r.pendingPermission == nil, "resolved")
_ = feed(r, #"{"type":"control_request","request_id":"req-10","request":{"subtype":"can_use_tool","tool_name":"ExitPlanMode","input":{"plan":"1. A\n2. B"}}}"#)
if case .plan(let plan)? = r.pendingPermission?.kind { check(plan == "1. A\n2. B", "plan text") } else { check(false, "plan kind") }
_ = feed(r, #"{"type":"control_cancel_request","request_id":"req-10"}"#)
check(r.pendingPermission == nil, "cancelled")
_ = feed(r, #"{"type":"control_request","request_id":"req-11","request":{"subtype":"can_use_tool","tool_name":"AskUserQuestion","input":{"questions":[{"question":"Welche Farbe?","header":"Farbe","multiSelect":false,"options":[{"label":"Rot","description":"warm"},{"label":"Blau","description":"kühl"}]}]}}}"#)
if case .questions(let qs)? = r.pendingPermission?.kind { check(qs.count == 1 && qs[0].options == ["Rot", "Blau"] && qs[0].details == ["warm", "kühl"], "questions") } else { check(false, "question kind") }

// 5. Errors: login hint, no duplicate when the error text was already shown.
let e = CCReducer()
_ = feed(e, #"{"type":"assistant","message":{"id":"m","model":"<synthetic>","content":[{"type":"text","text":"Invalid API key · Please run /login"}]},"isApiErrorMessage":true}"#)
_ = feed(e, #"{"type":"result","subtype":"success","is_error":true,"result":"Invalid API key · Please run /login"}"#)
let notices = e.items.compactMap { item -> CCNotice? in if case .notice(let n) = item.body { return n } else { return nil } }
check(notices.count == 1 && notices[0].level == .login, "login notice once: \(notices)")

// 6. Control responses to our own requests.
let m = CCReducer()
m.expect("c1", "set_model")
ev = feed(m, #"{"type":"control_response","response":{"subtype":"success","request_id":"c1","response":{"model":"sonnet"}}}"#)
check(ev == [.modelChanged("sonnet")], "set_model answer")
m.expect("c2", "initialize")
ev = feed(m, #"{"type":"control_response","response":{"subtype":"success","request_id":"c2","response":{"models":[{"value":"opus","displayName":"Opus"}],"commands":[{"name":"clear"}]}}}"#)
check(ev == [.models(["opus": "Opus"])] && m.slashCommands == ["clear"], "initialize answer")

// 7. A saved transcript (same shape, plus uuids, meta rows and command wrappers).
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cc-test-\(UUID().uuidString)/proj")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let file = dir.appendingPathComponent("22222222-2222-2222-2222-222222222222.jsonl")
let rows = [
    #"{"type":"user","uuid":"u0","isMeta":true,"message":{"role":"user","content":"Caveat: intern"}}"#,
    #"{"type":"user","uuid":"u1","sessionId":"22222222-2222-2222-2222-222222222222","message":{"role":"user","content":"Hallo Claude\n\nAnhänge (lokale Dateipfade, bei Bedarf lesen):\n/x/a.txt"}}"#,
    #"{"type":"assistant","uuid":"a1","message":{"id":"m1","content":[{"type":"text","text":"Hallo!"}]}}"#,
    #"{"type":"assistant","uuid":"a2","isSidechain":true,"message":{"id":"m2","content":[{"type":"text","text":"neben"}]}}"#,
    #"{"type":"user","uuid":"u2","message":{"role":"user","content":"<command-name>/clear</command-name>"}}"#,
    "kaputt",
]
try! rows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
let root = dir.deletingLastPathComponent()
let t = try! CCTranscript.load(file, root: root)
let users = t.items.compactMap { item -> (String, [String])? in if case .user(let text, _, let files) = item.body { return (text, files) } else { return nil } }
check(users.count == 1 && users[0].0 == "Hallo Claude" && users[0].1 == ["/x/a.txt"], "transcript user")
check(t.items.contains { item in if case .assistant("Hallo!") = item.body { return true } else { return false } }, "transcript answer")
check(!t.items.contains { item in if case .assistant("neben") = item.body { return true } else { return false } }, "sidechain hidden")
check(t.sessionID == "22222222-2222-2222-2222-222222222222", "transcript session")
check(CCTranscript.title(file) == "Hallo Claude", "title")
check(!CCTranscript.inside(URL(fileURLWithPath: "/etc/passwd"), root: root), "outside refused")
check((try? CCTranscript.load(URL(fileURLWithPath: "/etc/x.jsonl"), root: root)) == nil, "outside load refused")

// 8. A title after a picture larger than one read, a name Claude Code gave, the project folder.
let big = dir.appendingPathComponent("33333333-3333-3333-3333-333333333333.jsonl")
let picture = String(repeating: "A", count: 700_000)
try! (#"{"type":"queue-operation"}"# + "\n" + #"{"type":"user","cwd":"/var/mobile/X/Documents/Projects/My-App","message":{"role":"user","content":[{"type":"image","source":{"type":"base64","data":""# + picture + #""}},{"type":"text","text":"Was ist das?"}]}}"#)
    .write(to: big, atomically: true, encoding: .utf8)
check(CCTranscript.title(big) == "Was ist das?", "title behind a large picture")
check(CCTranscript.workingFolder(file) == nil, "no folder known")
let named = dir.appendingPathComponent("44444444-4444-4444-4444-444444444444.jsonl")
try! (#"{"type":"user","cwd":"/var/mobile/X/Documents/Projects/My-App","message":{"role":"user","content":"Hi"}}"# + "\n" + #"{"type":"ai-title","aiTitle":"Begrüßung"}"# + "\n").write(to: named, atomically: true, encoding: .utf8)
check(CCTranscript.title(named) == "Begrüßung", "given title")
check(CCTranscript.workingFolder(named) == "My-App", "working folder")
check(CCTranscript.find("44444444-4444-4444-4444-444444444444", root: root)?.lastPathComponent == named.lastPathComponent, "find by id")
check(CCTranscript.find("../../etc/passwd", root: root) == nil, "find refuses a path")
check(CCTranscript.belowProjects("/a/Documents/Projects") == "" && CCTranscript.belowProjects("/a/Documents/Projects/../x") == nil && CCTranscript.belowProjects("/tmp") == nil, "below projects")
check(CCTranscript.project(folder: "-private-var-mobile-Containers-Data-Application-1-Documents-Projects-My-App") == "My-App", "project name with a hyphen")
check(CCTranscript.project(folder: "-var-mobile-Documents-Projects") == "Alle Projekte", "all projects")
try? FileManager.default.removeItem(at: root)

// 9. Long and broken lines.
var small = CCLineSplitter(maxLine: 10)
check(small.feed(Data("0123456789abcdef".utf8)).isEmpty && small.dropped == 1, "too long: dropped")
lines = small.feed(Data("rest\n{}\n".utf8))
check(lines.map { String(decoding: $0, as: UTF8.self) } == ["{}"], "the rest of a dropped line is not a line")
check(CCLineSplitter.json(Data("warning{\"type\":\"x\"}".utf8)).map { String(decoding: $0, as: UTF8.self) } == "{\"type\":\"x\"}", "JSON behind a warning")
check(CCLineSplitter.json(Data("just text".utf8)) == nil, "no JSON")

// 10. The cost of one answer, not the running total; how full the context is.
func result(_ total: String, _ more: String = "") -> String { #"{"type":"result","subtype":"success","is_error":false,"result":"","total_cost_usd":"# + total + #","usage":{"input_tokens":5,"output_tokens":100}"# + more + "}" }
func costs(_ r: CCReducer) -> [Double] { r.items.compactMap { item in if case .usage(let u) = item.body { return (u.costUSD * 1000).rounded() / 1000 } else { return nil } } }
let c = CCReducer()
_ = feed(c, result("0.10")); _ = feed(c, result("0.25"))
check(costs(c) == [0.1, 0.15], "cost per answer: \(costs(c))")
_ = feed(c, #"{"type":"assistant","message":{"id":"x","model":"claude-opus-x","usage":{"input_tokens":900,"cache_read_input_tokens":49000},"content":[]}}"#)
_ = feed(c, result("0.30", #","modelUsage":{"claude-opus-x":{"contextWindow":200000,"outputTokens":9}}"#))
if case .usage(let u)? = c.items.last?.body { check(u.contextPercent == 25, "context: \(u.contextPercent)") } else { check(false, "usage row") }
let resumed = CCReducer()
resumed.expectResumedTotals()
_ = feed(resumed, result("4.00")); _ = feed(resumed, result("4.02"))
check(costs(resumed) == [0, 0.02], "resumed: earlier spend is not shown as this answer's: \(costs(resumed))")

// 11. "/clear": its own result does not end the message sent right after it.
c.beginClear()
c.addUser("Direkt danach", images: [], files: [])
_ = feed(c, #"{"type":"conversation_reset","new_conversation_id":"n","session_id":"s2"}"#)
ev = feed(c, result("0"))
check(c.busy && !ev.contains(.turnFinished(success: true)), "still busy after the result of /clear")
_ = feed(c, #"{"type":"stream_event","event":{"type":"message_start","message":{"id":"m9"}}}"#)
ev = feed(c, result("0.05"))
check(!c.busy && ev.contains(.turnFinished(success: true)) && costs(c) == [0.05], "then the real answer ends")

// 12. Requests this app does not know are reported, so they can be refused.
ev = feed(c, #"{"type":"control_request","request_id":"h1","request":{"subtype":"hook_callback"}}"#)
check(ev == [.unsupportedRequest(id: "h1", subtype: "hook_callback")], "unsupported request")
check(CCOutgoing.unsupported("h1", "hook_callback")?.contains("\"error\"") == true, "refusal")

// 13. A failed command is not a refusal; open questions end with the turn.
func tool(_ r: CCReducer, _ id: String) -> CCToolCall? { for i in r.items { if case .tool(let t) = i.body, t.id == id { return t } }; return nil }
_ = feed(c, #"{"type":"assistant","message":{"id":"b","model":"m","content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"cat x"}},{"type":"tool_use","id":"t2","name":"mcp__claude_ai__list_files","input":{}}]}}"#)
_ = feed(c, #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","is_error":true,"content":"cat: x: Permission denied"},{"type":"tool_result","tool_use_id":"t2","is_error":true,"content":"The user doesn't want to proceed with this tool use."}]}}"#)
check(tool(c, "t1")?.status == .failed && tool(c, "t2")?.status == .denied, "failed or refused")
check(tool(c, "t2")?.summary == "list files", "MCP name: \(tool(c, "t2")?.summary ?? "")")
_ = feed(c, #"{"type":"control_request","request_id":"q1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"ls"}}}"#)
_ = feed(c, result("0.06"))
check(c.pendingPermission == nil, "no question is left open")

// 14. The path shows while a Write is still streaming.
_ = feed(c, #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"w1","name":"Write","input":{}}}}"#)
_ = feed(c, #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"file_path\":\"/p/My App/a.swift\",\"content\":\"im"}}}"#)
check(tool(c, "w1")?.summary == "a.swift schreiben", "early path: \(tool(c, "w1")?.summary ?? "")")
check(CCReducer.describe(tool: "Write", input: [:]).title == "Datei schreiben", "no path yet")

// 15. Not the person's words: a skill's text, the summary after compacting.
let before = c.items.count
_ = feed(c, #"{"type":"user","isSynthetic":true,"message":{"role":"user","content":[{"type":"text","text":"Base directory for this skill"}]}}"#)
_ = feed(c, #"{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued"}}"#)
check(c.items.count == before, "synthetic text hidden")

// 16. Usage limit: said once.
_ = feed(c, #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","utilization":0.85,"resetsAt":1790000000}}"#)
_ = feed(c, #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","utilization":0.86}}"#)
let warnings = c.items.compactMap { item -> String? in if case .notice(let n) = item.body, n.level == .warning { return n.text } else { return nil } }
check(warnings.count == 1 && warnings[0].contains("(85 %)"), "limit: \(warnings)")

// 17. A plan carried out with edits accepted.
let go = CCJSON.object(String(CCOutgoing.allow("p1", inputJSON: "{}", mode: "acceptEdits")!.dropLast()))!
let updates = ((go["response"] as! [String: Any])["response"] as! [String: Any])["updatedPermissions"] as? [[String: Any]]
check(updates?.first?["type"] as? String == "setMode" && updates?.first?["mode"] as? String == "acceptEdits", "plan mode")

// 18. Diff.
let fresh = DiffEngine.diff(old: "", new: "Hallo\nWelt\n")
check(fresh.added == 2 && fresh.removed == 0, "new file: +\(fresh.added) −\(fresh.removed)")
let edit = DiffEngine.diff(old: "a\nb\nc\n", new: "a\nx\nc\n")
check(edit.lines == [.same("a"), .removed("b"), .added("x"), .same("c")], "edit: \(edit.lines)")
check(!DiffEngine.diff(old: "a", new: "a\n").isUnchanged && DiffEngine.diff(old: "a\n", new: "a\n").isUnchanged, "last line end")

// 19. Markdown.
check(CCMarkdown.parse("````md\n```swift\nlet a\n```\n````\nEnde") == [.code(language: "md", text: "```swift\nlet a\n```", closed: true), .paragraph("Ende")], "nested fence")
check(CCMarkdown.parse("1. Eins\n   ```sh\n   ls\n     -a\n   ```").last == .code(language: "sh", text: "ls\n  -a", closed: true), "indented fence")
check(CCMarkdown.parse("```kurz``` im Text") == [.paragraph("```kurz``` im Text")], "one-line code is no block")
check(CCMarkdown.parse("Text\n---\nmehr") == [.paragraph("Text"), .rule, .paragraph("mehr")], "rule after text")
check(CCMarkdown.parse("| a | b |\n|---|---|\n| `x | y` | 1 \\| 2 |") == [.table(header: ["a", "b"], rows: [["`x | y`", "1 | 2"]])], "table cells")

// 21. How the last launch ended.
check(CCCrash.find(log: "a\nb", foreground: false) == nil, "closed in the background: normal")
check(CCCrash.find(log: "a\niOS is ending Henge (willTerminate)", foreground: true) == nil, "closed by the person")
check(CCCrash.find(log: "a\nb", foreground: true)?.kind == .unknown, "gone from the screen")
check(CCCrash.find(log: "footprint[tool]: phys=9 MiB  available-before-jetsam=2000.0 MiB\nfootprint[tool]: phys=9 MiB  available-before-jetsam=120.5 MiB", foreground: true)?.kind == .memory, "memory")
check(CCCrash.find(log: "x\n*** FATAL SIGNAL 11 -- process is dying ***\n--- backtrace ---", foreground: false)?.text.contains("Signal 11") == true, "signal")
check(CCCrash.find(log: "[crash] uncaught exception: NSRange -- out of bounds", foreground: true)?.kind == .app, "exception")
check(CCCrash.find(log: "henge: term: /x/build/KryptoPilotTests: terminated: the tool hit a trap (x)\ntrapped at: y", foreground: true)?.text.hasPrefix("„KryptoPilotTests“") == true, "a program that took the app with it")
check(!CCCrash.excerpt("[macapps] terminal: run: KEY=geheim ./x\nok").contains("geheim") && CCCrash.excerpt("terminal: run: a\nok").hasSuffix("\nok"), "no commands in the report")
check(!CCCrash.excerpt("k sk-ant-oat01-Ab_c-9 ghp_abc123 Bearer xyz").contains("Ab_c") && !CCCrash.excerpt("ghp_abc123").contains("abc"), "no secrets in the report")

// 20. Export.
let md = CCExport.markdown([CCItem(id: "1", body: .user(text: "Hallo", images: [], files: ["/x/a.txt"])), CCItem(id: "2", body: .thinking("intern")), CCItem(id: "3", body: .assistant("Hi!"))], title: "Test")
check(md == "# Test\n\n## Du\n\nHallo\n\n_Datei: a.txt_\n\n## Claude\n\nHi!\n", "export: \(md)")

print(failures == 0 ? "OK – alle Tests bestanden" : "\(failures) Fehler")
exit(failures == 0 ? 0 : 1)
