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
