import Foundation

// Tests for the stream-json protocol layer (CCProtocol.swift). Run:
//   swiftc Overlay/ClaudeDEV/CCProtocol.swift tests/main.swift -o /tmp/cc-tests && /tmp/cc-tests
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
try? FileManager.default.removeItem(at: root)

print(failures == 0 ? "OK – alle Protokolltests bestanden" : "\(failures) Fehler")
exit(failures == 0 ? 0 : 1)
