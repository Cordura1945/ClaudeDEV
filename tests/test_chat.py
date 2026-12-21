"""Compile the actual delivery state machine against a local deterministic terminal.
Replace UIKit, time, persistence and notifications only. No account or network needed."""
from pathlib import Path
import tempfile, subprocess, sys
root = Path(__file__).resolve().parents[1]
src = root / "Overlay/ClaudeDEV"
upstream = Path(sys.argv[1]).resolve() / "ios/Henge/TerminalScreen.swift"
bridge = (src / "DEVBridge.swift").read_text()
events = (src / "DEVEvents.swift").read_text()
events = events[events.index("@MainActor"):events.index("    private var bg =")] + """
    private func persist() {}
    private func finishBackground() {}
    private func notify(_ title: String, _ details: String, key: String) {}
    static let transcriptRoot = URL(fileURLWithPath: "/tmp/fixtures")
""" + events[events.index("    func launching()"):events.index("    func configure()")] + events[events.index("    func ended("):events.index("    func background(")] + "}\n"
events = events.replace(": NSObject, ObservableObject, UNUserNotificationCenterDelegate","")
bridge = bridge[bridge.index("@MainActor"):].replace(": ObservableObject","").replace("ProcessInfo.processInfo.systemUptime","Clock.value").replace("UIApplication.shared.applicationState == .active","Clock.foreground")
mocks = r'''
import Foundation
@MainActor enum Clock { static var value = 0.0; static var foreground = true }
struct MacApp {}
enum JITBootstrap { static let ready = true }
func henge_tl_ran_program() -> Int { 0 }
enum DEVBuildStore { struct Store { let busy = false }; static let shared = Store() }
@MainActor final class TerminalSession {
    static let shared = TerminalSession()
    var started = false
    var writes: [String] = []
    private var screen = TerminalScreen(cols: 64, rows: 45)
    func resize(cols: Int, rows: Int) { screen.resize(cols: cols, rows: rows) }
    func start(_ app: MacApp, arguments: String) { started = true }
    func read<T>(_ f: (TerminalScreen) -> T) -> T { f(screen) }
    func paste(_ text: String) { writes.append(text) }
    func send(_ text: String) { writes.append(text) }
    func paint(_ value: String = "", footer: String = "⏵⏵ auto mode on") {
        screen = TerminalScreen(cols: 64, rows: 45)
        let rule = String(repeating: "─", count: 62)
        screen.feed(Array("\u{1b}[?2004h\(rule)\r\n❯ \(value)\r\n\(rule)\r\n\(footer)".utf8))
    }
}
'''
checks = r'''
@main struct ChatTest {
    @MainActor static func main() {
        let session = DEVSession.shared, cli = TerminalSession.shared, bridge = DEVBridge()
        let id = UUID().uuidString
        @MainActor func advance(_ dt: Double = 0.3) { Clock.value += dt; bridge.tick() }
        @MainActor func event(_ name: String, _ text: String? = nil, sid: String? = nil) {
            session.accept(event:name,id:sid ?? id,path:nil,notificationType:nil,prompt:text)
        }
        bridge.start(MacApp(), arguments:"")
        bridge.begin(.message("Hallo"),entries:[])
        advance()
        precondition(cli.writes.isEmpty)
        event("SessionStart")
        cli.paint(); advance(); advance()
        precondition(cli.writes == ["Hallo"])
        bridge.begin(.message("Duplicate"),entries:[])
        cli.paint("Hal"); advance(); advance()
        precondition(cli.writes == ["Hallo"])
        cli.paint("Hallo"); advance(); advance(); advance()
        precondition(cli.writes == ["Hallo","\r"] && session.phase != .working && bridge.delivered == 0)
        event("UserPromptSubmit","Hallo"); advance()
        precondition(bridge.delivered == 1 && session.phase == .working && !bridge.canSubmit)
        event("PermissionRequest")
        cli.paint(footer:"Do you want to proceed? Esc to reject"); advance()
        bridge.begin(.message("Unsafe"),entries:[]); advance()
        precondition(cli.writes.count == 2 && bridge.needsAction)
        cli.paint(footer:"esc to interrupt"); advance()
        event("Stop"); cli.paint(); advance(); advance()
        precondition(bridge.ready && bridge.canSubmit)
        cli.paint(footer:"Resume session · Type to search · Esc to close")
        bridge.begin(.message("Hallo"),entries:[]); advance()
        precondition(cli.writes.count == 2 && !bridge.canSubmit)
        cli.paint(); advance(); bridge.review(); advance(); advance()
        let old = DEVEntry(id:"old",kind:.user,text:"Hallo")
        bridge.begin(.message("Hallo"),entries:[old])
        cli.paint("Hallo"); advance(); advance()
        session.observeTranscript([old]); advance()
        precondition(bridge.delivered == 1 && cli.writes.count == 4)
        session.observeTranscript([old,DEVEntry(id:"new",kind:.user,text:"Hallo")]); advance()
        precondition(bridge.delivered == 2)
        event("Stop"); cli.paint(); advance(); advance()
        bridge.begin(.message("Timeout"),entries:[])
        cli.paint("Timeout"); advance(); advance()
        advance(15); advance(15)
        precondition(cli.writes.count == 6 && bridge.inReview && bridge.delivered == 2)
        cli.paint(); advance(); bridge.review(); advance(); advance()
        bridge.begin(.message("Pause"),entries:[])
        bridge.leave(); cli.paint("Pause"); advance()
        precondition(cli.writes.last == "Pause" && cli.writes.count == 7 && bridge.inReview)
        cli.paint(); advance(); bridge.review(); advance(); advance()
        bridge.begin(.model,entries:[]); cli.paint("/model"); advance(); advance()
        cli.paint(footer:"Select model · Enter to select"); advance()
        precondition(bridge.panel && cli.writes.suffix(2) == ["/model", "\r"])
        cli.paint(); bridge.dismissPanel(); advance(); advance()
        bridge.begin(.newChat,entries:[]); cli.paint("/clear"); advance(); advance()
        event("SessionStart",sid:UUID().uuidString); cli.paint(); advance(); advance()
        precondition(bridge.switched == 1)
        advance() // sample the stable, empty editor again before painting a reply
        bridge.begin(.resume(id.lowercased()),entries:[])
        precondition(cli.writes.last == "/resume " + id.lowercased())
        cli.paint("/resume " + id.lowercased()); advance(); advance()
        precondition(cli.writes.last == "\r")
        event("SessionStart"); cli.paint(); advance(); advance()
        precondition(bridge.switched == 2)
        print("Chat delivery, duplicate, permission, resume menu, transcript replay, timeout, interruption, model and session tests passed")
    }
}
'''
with tempfile.TemporaryDirectory() as output:
    tmp = Path(output)
    code = tmp / "Harness.swift"
    code.write_text(mocks + (events + bridge).replace("@Published ", "") + checks)
    subprocess.run(["swiftc",str(upstream),str(src / "DEVPrompt.swift"),str(src / "DEVTranscript.swift"),str(code),"-o",str(tmp / "test")],check=True)
    subprocess.run([str(tmp / "test")],check=True)
