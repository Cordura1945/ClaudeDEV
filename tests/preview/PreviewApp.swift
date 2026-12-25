import SwiftUI

@main struct PreviewApp: App {
    init() { if Script.scene != "selftest" { Demo.files() } }
    var body: some Scene { WindowGroup { PreviewRoot() } }
}

struct PreviewRoot: View {
    var body: some View {
        Group {
            switch Script.scene {
            case "drawer":
                CCDrawer(close: {}, openDestination: { _ in }, newChat: {}, openSettings: {}, openTerminal: {}).background(DEVStyle.sidebar.ignoresSafeArea())
            case "settings": NavigationStack { DEVSetupView(openLogin: {}) }
            case "workspace": DEVWorkspaceView()
            default: DEVChatView(openDestination: { _ in })
            }
        }
        .foregroundStyle(DEVStyle.ink)
        .task {
            let engine = ClaudeEngine.shared
            if Script.scene == "selftest" { await SelfTest.run(); return }
            if Script.scene == "crash" {
                try? "footprint[tool]: available-before-jetsam=90.0 MiB".write(to: HengeLog.logFileURL.deletingLastPathComponent().appendingPathComponent("henge-prev.log"), atomically: true, encoding: .utf8)
                UserDefaults.standard.set(true, forKey: ClaudeEngine.foregroundKey)
            }
            engine.configure()
            engine.setAllowAll(Script.scene == "allowall")
            try? await Task.sleep(for: .milliseconds(400))
            switch Script.scene {
            case "chat", "permission", "table", "allowall": engine.send("Mach die Temperatur größer und lass sie sich weich ändern.", attachments: [])
            case "plan", "question": engine.send("Ich hätte gern ein Widget für die Wetter-App.", attachments: [])
            default: break
            }
            // Tells run.sh that the picture can be taken.
            try? await Task.sleep(for: .seconds(3))
            try? Data().write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ready"))
        }
    }
}

enum Demo {
    static func files() {
        let fm = FileManager.default
        for k in [ClaudeEngine.resumeKey, ClaudeEngine.interruptedKey] { UserDefaults.standard.removeObject(forKey: k) } // each scene is new
        for p in ["Wetter", "Notizen", "Pixel-Editor"] { try? fm.createDirectory(at: TerminalSession.projects.appendingPathComponent(p), withIntermediateDirectories: true) }
        let chats = [("Wetter", "Mach die Temperatur größer und lass sie sich weich ändern", 600.0), ("Wetter", "Widget mit den nächsten vier Stunden", 7200),
                     ("Notizen", "Suche in allen Notizen, auch in Anhängen", 90000), ("Pixel-Editor", "Warum stürzt die App beim Export ab?", 260000)]
        for (i, c) in chats.enumerated() {
            let dir = ClaudeEngine.transcriptRoot.appendingPathComponent("-private-var-mobile-Documents-Projects-" + c.0)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let f = dir.appendingPathComponent("0000000\(i)-0000-0000-0000-000000000000.jsonl")
            try? #"{"type":"user","message":{"role":"user","content":\#(Script.quoted(c.1))}}"#.write(to: f, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -c.2)], ofItemAtPath: f.path)
        }
    }
}

/// The engine against a scripted Claude Code. Prints SELFTEST OK or what failed.
@MainActor enum SelfTest {
    static var failures = 0
    static func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("SELFTEST FAIL: \(what)") } }
    static func settle() async { try? await Task.sleep(for: .milliseconds(200)) }
    static func run() async {
        let e = ClaudeEngine.shared, t = TerminalSession.shared, d = UserDefaults.standard
        for k in [ClaudeEngine.resumeKey, ClaudeEngine.interruptedKey, ClaudeEngine.projectKey, ClaudeEngine.modelKey, ClaudeEngine.modeKey, ClaudeEngine.allowAllKey] { d.removeObject(forKey: k) }
        let a = "aaaaaaaa-0000-0000-0000-000000000000", b = "bbbbbbbb-0000-0000-0000-000000000000"

        // A chat cut off at the last launch comes back, and starts in the folder it was held in.
        let project = TerminalSession.projects.appendingPathComponent("My-App")
        try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let dir = ClaudeEngine.transcriptRoot.appendingPathComponent("-Documents-Projects-My-App")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(a + ".jsonl")
        try? #"{"type":"user","cwd":"/old/Documents/Projects/My-App","message":{"role":"user","content":"Früher"}}"#.appending("\n").write(to: file, atomically: true, encoding: .utf8)
        d.set(a, forKey: ClaudeEngine.interruptedKey)
        try? "footprint[tool]: available-before-jetsam=90.0 MiB".write(to: HengeLog.logFileURL.deletingLastPathComponent().appendingPathComponent("henge-prev.log"), atomically: true, encoding: .utf8)
        d.set(true, forKey: ClaudeEngine.foregroundKey)
        e.configure()
        for _ in 0..<25 where e.items.isEmpty { await settle() } // the first read right after installing is slow
        check(e.items.count == 1 && e.sessionID == a, "interrupted chat restored: \(e.items.count) \(e.sessionID ?? "nil")")
        check(e.send("Weiter", attachments: []), "sent")
        check(t.argv.contains("--resume") && t.argv.contains(a), "started with --resume")
        check(t.argv.contains("claude-opus-5-6") && e.selectedModel == "claude-opus-5-6", "starts with Opus 5.6")
        check(e.crash?.kind == .memory && e.crashReport != nil, "says why the last launch ended")
        check(e.needsToStayAwake, "stays awake while Claude works")
        check(t.cwd == project.path, "in the chat's folder: \(t.cwd ?? "nil")")
        check(e.state == .working && !e.booted, "working, not booted")
        t.emit(#"{"type":"system","subtype":"init","session_id":"\#(a)","model":"claude-opus-5-6"}"#)
        await settle()
        check(e.booted && d.string(forKey: ClaudeEngine.interruptedKey) == a, "remembered while the answer runs")
        check(e.commands.contains("compact"), "commands reported")

        // A request nobody here can answer is refused, not left hanging.
        t.emit(#"{"type":"control_request","request_id":"h1","request":{"subtype":"hook_callback"}}"#)
        await settle()
        check(t.written.last?.contains("\"h1\"") == true && t.written.last?.contains("error") == true, "unknown request refused")

        // Stop answers every open question.
        for i in 1...2 { t.emit(#"{"type":"control_request","request_id":"p\#(i)","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"ls"}}}"#) }
        await settle()
        check(e.pendingPermission != nil, "asked")
        e.stop()
        check(e.pendingPermission == nil && t.written.filter { $0.contains("\"deny\"") }.count == 2, "both denied by stop")

        // "Alles erlauben": what is open and what comes is allowed; questions and plan mode still wait.
        func ask(_ id: String, _ tool: String = "Bash", _ input: String = #"{"command":"ls"}"#) async {
            t.emit(#"{"type":"control_request","request_id":"\#(id)","request":{"subtype":"can_use_tool","tool_name":"\#(tool)","input":\#(input)}}"#)
            await settle()
        }
        func allowed(_ id: String) -> Bool { t.written.contains { $0.contains("\"\(id)\"") && $0.contains("\"allow\"") } }
        check(!e.allowAll, "off at first")
        await ask("x1")
        check(e.pendingPermission != nil && !allowed("x1"), "asks while it is off")
        e.setAllowAll(true)
        check(e.pendingPermission == nil && allowed("x1"), "allows what is open")
        await ask("x2")
        check(e.pendingPermission == nil && allowed("x2"), "allows what comes")
        await ask("x3", "AskUserQuestion", #"{"questions":[{"question":"Farbe?","header":"Farbe","multiSelect":false,"options":[{"label":"Rot"},{"label":"Blau"}]}]}"#)
        check(e.pendingPermission != nil && !allowed("x3"), "a question still waits")
        if let p = e.pendingPermission { e.answer(p, questions: ["Farbe?": "Rot"]) }
        e.setPermissionMode("plan")
        await ask("x4")
        check(e.pendingPermission != nil && !allowed("x4"), "plan mode still asks")
        if let p = e.pendingPermission { e.answer(p, allow: false) }
        e.setPermissionMode("default")
        e.setAllowAll(false)
        await ask("x5")
        check(e.pendingPermission != nil && !allowed("x5"), "asks again when it is off")
        Script.result(cost: 1, session: a)
        await settle()
        check(e.state == .ready && d.string(forKey: ClaudeEngine.interruptedKey) == nil, "finished and forgotten")

        // iOS may close the waiting app in the background: the chat is remembered only for that time.
        check(!e.needsToStayAwake, "may rest when finished")
        e.background(true)
        check(d.string(forKey: ClaudeEngine.interruptedKey) == a, "remembered in the background")
        e.background(false)
        check(d.string(forKey: ClaudeEngine.interruptedKey) == nil, "forgotten back on screen")

        // A new chat and at once a message: the result of /clear does not end it.
        e.newChat()
        check(e.items.isEmpty, "cleared")
        check(e.send("Neu", attachments: []), "sent after clear")
        t.emit(#"{"type":"conversation_reset","session_id":"\#(b)"}"#)
        Script.result(cost: 0, session: b)
        await settle()
        check(e.state == .working && e.sessionID == b, "still working")
        t.emit(#"{"type":"assistant","session_id":"\#(b)","message":{"id":"m","model":"claude-opus-5-6","content":[{"type":"text","text":"Hi"}]}}"#)
        Script.result(cost: 0.02, session: b)
        await settle()
        check(e.state == .ready, "finished")

        e.setModel("haiku")
        await settle()
        check(e.activeModel.isEmpty && e.selectedModel == "haiku", "the header shows the model chosen")
        e.setModel("")
        e.processEnded(1)
        check(e.isExited && e.pendingResume == b, "goes on there next time")
        check(e.delete(file) && !FileManager.default.fileExists(atPath: file.path), "deleted")
        print(failures == 0 ? "SELFTEST OK" : "SELFTEST: \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
