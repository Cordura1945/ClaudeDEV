import Foundation

/// Plays Claude Code: answers what the chat writes with made-up stream-json, so the real engine and UI are at work.
enum Script {
    static var scene: String { CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") } ?? "empty" }
    static let session = "11111111-1111-1111-1111-111111111111"
    private static func emit(_ json: String) { TerminalSession.shared.emit(json) }
    static func quoted(_ s: String) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self) }
    private static func assistant(_ blocks: String) { emit(#"{"type":"assistant","message":{"id":"\#(UUID().uuidString)","model":"claude-opus-5-6","usage":{"input_tokens":2100,"cache_read_input_tokens":41000},"content":[\#(blocks)]}}"#) }
    private static func text(_ s: String) { assistant(#"{"type":"text","text":\#(quoted(s))}"#) }
    private static func tool(_ id: String, _ name: String, _ input: String, output: String? = nil) {
        assistant(#"{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":\#(input)}"#)
        if let output { emit(#"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"\#(id)","content":\#(quoted(output))}]}}"#) }
    }
    private static func ask(_ id: String, _ name: String, _ input: String, tool: String, extra: String = "") {
        emit(#"{"type":"control_request","request_id":"\#(id)","request":{"subtype":"can_use_tool","tool_name":"\#(name)","tool_use_id":"\#(tool)","input":\#(input)\#(extra)}}"#)
    }
    static func result(cost: Double, session: String = Script.session) {
        emit(#"{"type":"result","subtype":"success","is_error":false,"result":"","session_id":"\#(session)","duration_ms":18400,"num_turns":4,"total_cost_usd":\#(cost),"usage":{"input_tokens":2100,"cache_read_input_tokens":41000,"output_tokens":1240},"modelUsage":{"claude-opus-5-6":{"contextWindow":200000,"outputTokens":1240}}}"#)
    }
    private static let edit = #"{"file_path":"/Projects/Wetter/Sources/WeatherView.swift","old_string":"    Text(\"\\(temp)°\")\n        .font(.title)","new_string":"    Text(temp, format: .number.precision(.fractionLength(0)))\n        .font(.system(size: 64, weight: .thin))\n        .contentTransition(.numericText())"}"#

    static func answer(_ line: String) {
        guard let o = CCJSON.object(line), let type = o["type"] as? String else { return }
        if type == "control_request", let id = o["request_id"] as? String, let sub = (o["request"] as? [String: Any])?["subtype"] as? String {
            let body = sub == "initialize" ? #"{"commands":[{"name":"compact","description":"Unterhaltung zusammenfassen"},{"name":"context","description":"Zeigt, was den Kontext füllt"},{"name":"code-review","description":"Änderungen prüfen lassen"},{"name":"usage","description":"Verbrauch und Limits"}],"models":[]}"# : "{}"
            emit(#"{"type":"control_response","response":{"subtype":"success","request_id":"\#(id)","response":\#(body)}}"#)
            return
        }
        guard type == "user" else { return }
        if scene == "selftest" { return } // the test answers itself
        emit(#"{"type":"system","subtype":"init","session_id":"\#(session)","model":"claude-opus-5-6","permissionMode":"default"}"#)
        switch scene {
        case "chat", "allowall":
            tool("t1", "Read", #"{"file_path":"/Projects/Wetter/Sources/WeatherView.swift"}"#, output: "import SwiftUI\n…")
            tool("t2", "Edit", edit, output: "ok")
            tool("t3", "Bash", #"{"command":"make ipa","description":"App bauen"}"#, output: "Built Wetter.ipa (1.8 MB)")
            text("Die Temperatur ist jetzt groß und **animiert**, wenn sie sich ändert:\n\n```swift\nText(temp, format: .number)\n    .contentTransition(.numericText()) // weiches Umblättern\n```\n\n- `WeatherView.swift` angepasst\n- App gebaut, die IPA liegt in **Shared**")
            result(cost: 0.041)
        case "table":
            text("Alle Schritte haben geklappt.\n\n| Schritt | Ergebnis |\n|---|---|\n| Prüfen | `clang` 21.0.0 und `iPhoneOS.sdk` sind vorhanden. |\n| EXE-Test | Die EXE wurde gebaut (321 KB) und danach gelöscht. Ob sie unter Windows startet, ist damit nicht geprüft. |\n| `nbash` und `install` | Neu gebaut, kurz getestet und in `Toolchain/bin-next` ersetzt. |\n| Zwei Textdateien | Schon da. |\n\nDanach geht der Text weiter.")
            result(cost: 0.02)
        case "permission":
            text("Ich lege die neue Schriftgröße direkt in der Ansicht fest.")
            tool("t2", "Edit", edit)
            ask("r1", "Edit", edit, tool: "t2", extra: #","permission_suggestions":[{"type":"setMode","mode":"acceptEdits","destination":"session"}]"#)
        case "plan":
            let plan = quoted("### Widget für die Wetter-App\n\n1. Gemeinsames Modell `Forecast` anlegen\n2. Widget-Erweiterung mit kleiner und mittlerer Größe\n3. Aktualisierung alle 30 Minuten\n4. Bauen und die IPA in **Shared** ablegen")
            tool("t4", "ExitPlanMode", #"{"plan":\#(plan)}"#)
            ask("r2", "ExitPlanMode", #"{"plan":\#(plan)}"#, tool: "t4")
        case "question":
            let q = #"{"questions":[{"question":"Welche Größe soll das Widget haben?","header":"Größe","multiSelect":false,"options":[{"label":"Klein","description":"Nur Temperatur und Symbol"},{"label":"Mittel","description":"Dazu die nächsten vier Stunden"}]}]}"#
            tool("t5", "AskUserQuestion", q)
            ask("r3", "AskUserQuestion", q, tool: "t5")
        default: text("OK"); result(cost: 0.01)
        }
    }
}
