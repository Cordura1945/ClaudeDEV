import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
let fixture = """
{"uuid":"a","type":"user","message":{"content":"Build my project"}}
{"uuid":"b","type":"assistant","message":{"content":[{"type":"thinking","thinking":"hidden"},{"type":"text","text":"I will run the build."},{"type":"tool_use","name":"build","input":{"token":"secret"}}]}}
{"uuid":"b","type":"assistant","message":{"content":[{"type":"thinking","thinking":"hidden"},{"type":"text","text":"I will run the build."},{"type":"tool_use","name":"build"}]}}
{"uuid":"c","type":"user","message":{"content":[{"type":"tool_result","is_error":true,"content":"private output"}]}}
{"uuid":"d","type":"assistant","isSidechain":true,"message":{"content":"isolated agent"}}
{"uuid":"e","type":"user","message":{"content":"<system-reminder>internal</system-reminder>"}}
{"uuid":"incomplete",
"""
let parsed = DEVTranscript.parse(Data(fixture.utf8))
check(parsed.count == 4, "Transcript deduplication / filtering")
check(parsed.map(\.kind) == [.user, .assistant, .tool, .result], "Unexpected message types")
check(!parsed.map(\.text).joined().contains("hidden"), "Leaked reasoning")
check(!parsed.map(\.text).joined().contains("secret"), "Leaked tool parameters")
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let root = temp.appendingPathComponent("root")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
let outside = temp.appendingPathComponent("outside.jsonl")
try Data(fixture.utf8).write(to: outside)
let file = root.appendingPathComponent("valid.jsonl")
try Data(fixture.utf8).write(to: file)
check(DEVTranscript.inside(file, root: root), "Valid transcript denied")
check(!DEVTranscript.inside(outside, root: root), "Outside path admitted")
let symlink = root.appendingPathComponent("link.jsonl")
try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)
check(!DEVTranscript.inside(symlink, root: root), "Symlink escaped root")
let read = try DEVTranscript.read(file, root: root)
check(read == parsed, "Read/parse discrepancy")
let changes = DiffEngine.diff(old: "a\nb\nc", new: "a\nx\nc")
check(changes.added == 1 && changes.removed == 1, "Diff counts")
print("Transcript, path confinement and diff tests passed")

func surface(_ rows: [String]) -> DEVPrompt {
    let terminal = TerminalScreen(cols: 64, rows: 45)
    terminal.feed(Array(("\u{1b}[?2004h" + rows.joined(separator: "\r\n")).utf8))
    return DEVPrompt(terminal)
}
let rule = String(repeating: "─", count: 62)
let footer = "⏵⏵ auto mode on (shift+tab to cycle)"
let idle = surface(["Claude Code v2.1.332", rule,"❯ ",rule,footer])
check(idle.idle, "Plain Claude prompt must be ready")
check(!surface([]).idle, "Blank startup screen")
check(!surface(["Select an account","❯ 1. Login","2. Exit"]).idle, "No login input")
check(!surface([rule,"❯ ",rule,"esc to interrupt"]).idle, "Don't send when busy")
check(!surface([rule,"❯ 087684",rule,footer]).idle, "Do not append to existing draft")
check(!surface([rule,"❯ 087684/resume",rule,footer]).echoes("087684"), "Reject merged commands")
check(surface([rule,"❯ 463737",rule,footer]).echoes("463737"), "Native message echo")
check(surface([rule,"❯ Grüß dich 🦉",rule,footer]).echoes("Grüß dich 🦉"), "Unicode echo")
check(surface([rule,"❯ eine Zeile","  noch eine",rule,footer]).echoes("eine Zeile\nnoch eine"), "Wrapped prompt")
check(surface([rule,"❯ [Pasted text #1 +4 lines]",rule,footer]).echoes("a\nb\nc\nd"), "Long paste")
check(surface([rule,"❯ /model",rule,"/model Select your model"]).echoes("/model"), "Model command")
check(!surface([rule,"❯ ",rule,"Resume session","No sessions match","Type to search · Esc to close"]).idle, "Resume must block")
check(surface([rule,"❯ ",rule,"Do you want to proceed?", "Esc to reject"]).mode == .question, "Reject permission dialog")
check(!surface([rule,"❯ 1. Allow","  2. Deny",rule]).idle, "No numbering as message")
check(DEVPrompt.matches("Hallo", "Hallo"), "Receipt")
check(!DEVPrompt.matches("Hallo", "Hallo/resume"), "No partial receipt")
check(DEVPrompt.matches("Hallo\nWelt", "<pasted_content id=\"a\">\nHallo\r\nWelt\n</pasted_content>"), "Wrapped receipt")
print("ClaudeDEV editor and receipt tests passed")
