import Foundation
import SwiftUI
import UIKit
import UserNotifications

/// Runs the real Claude Code in its headless stream-json mode and keeps the chat's state.
/// Foundry runs one program per app launch, so the process stays up for the whole launch: "Neuer Chat" uses Claude
/// Code's own /clear, a model change its set_model request. Continuing an older session needs `--resume` at start:
/// before the first message it starts that way directly, afterwards it is remembered for the next launch.
@MainActor
final class ClaudeEngine: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = ClaudeEngine()

    enum State: Equatable {
        case idle            // not started in this launch
        case starting
        case ready
        case working
        case exited(String)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var items: [CCItem] = []
    @Published private(set) var sessionID: String?
    /// The model the person chose ("" = Claude Code's default) and the one Claude Code reports.
    @Published private(set) var selectedModel = ""
    @Published private(set) var activeModel = ""
    @Published private(set) var permissionMode = "default"
    @Published private(set) var retrying = ""
    @Published private(set) var models: [String: String] = [:]
    @Published private(set) var turnStarted: Date?
    @Published private(set) var notificationPermission = "Nicht abgefragt"
    /// A saved session being read (not the live one).
    @Published private(set) var viewing: URL?
    @Published private(set) var viewingItems: [CCItem] = []

    private let reducer = CCReducer()
    private let terminal = TerminalSession.shared
    private var requestCounter = 0
    private var backgrounded = false
    private var bgTask = UIBackgroundTaskIdentifier.invalid
    private let defaults = UserDefaults.standard
    /// Bytes from the program's thread, folded on the main thread in batches.
    private let inbox = Inbox()

    nonisolated static let resumeKey = "claudedev.resumeOnLaunch"
    nonisolated static let modelKey = "claudedev.model"
    nonisolated static let modeKey = "claudedev.permissionMode"
    nonisolated static let tokenAccount = "oauth"

    var isExited: Bool { if case .exited = state { return true }; return false }
    var isRunning: Bool { state == .ready || state == .working || state == .starting }
    var busy: Bool { state == .working || state == .starting && reducer.busy }
    var pendingPermission: CCPermission? { reducer.pendingPermission }
    var hasStarted: Bool { state != .idle }
    var pendingResume: String? { defaults.string(forKey: Self.resumeKey) }
    var preferredModel: String { defaults.string(forKey: Self.modelKey) ?? "" }

    nonisolated static var transcriptRoot: URL { TerminalSession.home.appendingPathComponent(".claude/projects", isDirectory: true) }

    private override init() {
        super.init()
        permissionMode = defaults.string(forKey: Self.modeKey) ?? "default"
        selectedModel = defaults.string(forKey: Self.modelKey) ?? ""
    }

    // MARK: what can be started

    var claudeApp: MacApp? {
        MacAppsStore.shared.apps.first { $0.canRun && URL(fileURLWithPath: $0.executable).lastPathComponent.lowercased().hasPrefix("claude") }
    }
    /// Why the chat cannot start now, in plain words; nil when it can.
    var blocker: String? {
        if case .exited(let why) = state { return why }
        if claudeApp == nil { return "Claude Code ist noch nicht importiert." }
        if !JITBootstrap.ready { return "JIT ist nicht aktiv." }
        if DEVBuildStore.shared.busy { return "Ein Build läuft gerade." }
        if !terminal.started && henge_tl_ran_program() != 0 {
            return "In diesem App-Start lief schon ein anderes Programm. Schließe ClaudeDEV ganz und öffne es neu."
        }
        if terminal.started && state == .idle {
            return "Claude Code läuft im Terminal. Für den Chat ClaudeDEV ganz schließen und neu öffnen."
        }
        return nil
    }

    // MARK: start

    private func start(resume: String?) -> Bool {
        guard state == .idle || isFailed else { return isRunning }
        if let b = blocker { fail(b); return false }
        guard let app = claudeApp else { return false }
        var argv = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--include-partial-messages", "--permission-prompt-tool", "stdio"]
        if ["default", "acceptEdits", "plan"].contains(permissionMode) { argv += ["--permission-mode", permissionMode] }
        let m = preferredModel
        if !m.isEmpty, m.range(of: #"^[A-Za-z0-9._\[\]-]{1,80}$"#, options: .regularExpression) != nil { argv += ["--model", m] }
        if let id = resume, UUID(uuidString: id) != nil { argv += ["--resume", id.lowercased()] }
        defaults.removeObject(forKey: Self.resumeKey)
        state = .starting
        let inbox = self.inbox
        terminal.rawSink = { data in inbox.add(data) }
        inbox.onReady = {
            DispatchQueue.main.async { MainActor.assumeIsolated { ClaudeEngine.shared.drain() } }
        }
        var extraEnv: [String] = []
        if let token = DEVKeychain.read(Self.tokenAccount), !token.isEmpty { extraEnv.append("CLAUDE_CODE_OAUTH_TOKEN=" + token) }
        terminal.start(app, arguments: "", argv: argv, pipe: true, extraEnv: extraEnv)
        HengeLog.log("claudedev", "chat: started Claude Code in stream-json mode\(resume == nil ? "" : " (resume)")")
        requestCounter += 1
        let initID = "init-\(requestCounter)"
        reducer.expect(initID, "initialize")
        write(CCOutgoing.control(initID, ["subtype": "initialize"]))
        return true
    }
    private var isFailed: Bool { if case .failed = state { return true }; return false }

    /// Called from the patched terminal when the program has ended.
    func processEnded(_ code: Int32) {
        guard state != .idle else { return } // the terminal (not the chat) ran it
        drain()
        let wasBusy = reducer.busy
        reducer.setBusy(false)
        let text = code == 0 ? "Claude Code wurde beendet." : "Claude Code wurde beendet (Code \(code))."
        reducer.addNotice(.error, text + " Schließe ClaudeDEV ganz und öffne die App neu, um weiterzumachen.")
        if let id = sessionID { defaults.set(id, forKey: Self.resumeKey) }
        publish()
        state = .exited(text + " ClaudeDEV ganz schließen und neu öffnen.")
        if wasBusy { notify("Claude Code beendet", "Die Sitzung wurde unterbrochen. Beim nächsten Start geht es dort weiter.", key: "exit") }
        endBackgroundTask()
    }
    func startFailed(_ why: String) {
        guard state != .idle else { return }
        reducer.setBusy(false)
        state = .exited("Claude Code konnte nicht starten: \(why)")
        reducer.addNotice(.error, "Claude Code konnte nicht starten: \(why)")
        publish()
    }
    private func fail(_ message: String) {
        reducer.addNotice(.warning, message)
        publish()
    }

    // MARK: sending

    struct Attachment { let path: String; let isImage: Bool }

    /// Sends a message. Returns false when nothing was sent (the draft stays).
    @discardableResult
    func send(_ text: String, attachments: [Attachment]) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty, !busy, reducer.pendingPermission == nil else { return false }
        closeViewer()
        var images: [CCOutgoing.Image] = [], shownImages: [String] = [], files: [String] = []
        for a in attachments {
            if a.isImage, let data = try? Data(contentsOf: URL(fileURLWithPath: a.path)), data.count <= 5_000_000 {
                images.append(.init(mediaType: Self.mediaType(a.path), base64: data.base64EncodedString()))
                shownImages.append(a.path)
            } else { files.append(a.path) }
        }
        var wire = trimmed
        if !files.isEmpty { wire += CCReducer.attachmentMarker + files.joined(separator: "\n") }
        guard wire.utf8.count <= 400_000 else { fail("Die Nachricht ist zu lang."); return false }
        if !isRunning {
            let resume = pendingResume
            guard start(resume: resume) else { return false }
        }
        guard let line = CCOutgoing.user(wire, images: images, session: sessionID) else { return false }
        reducer.addUser(trimmed, images: shownImages, files: files)
        state = .working
        turnStarted = Date()
        publish()
        write(line)
        return true
    }

    /// Claude Code's own "/clear": a new session in the same process, the old one stays in the history.
    func newChat() {
        closeViewer()
        guard isRunning else {
            reducer.reset(); sessionID = nil; defaults.removeObject(forKey: Self.resumeKey); publish(); return
        }
        guard !busy else { return }
        reducer.reset()
        sessionID = nil
        publish()
        // A local command: Claude Code may answer it without a model turn, so the chat does not wait for one.
        write(CCOutgoing.user("/clear", session: nil))
    }

    func stop() {
        guard isRunning else { return }
        if let p = reducer.pendingPermission { answer(p, allow: false, message: "Abgebrochen.") }
        requestCounter += 1
        let id = "stop-\(requestCounter)"
        reducer.expect(id, "interrupt")
        write(CCOutgoing.control(id, ["subtype": "interrupt"]))
        let turn = turnStarted
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.state == .working, self.turnStarted == turn else { return }
            self.reducer.setBusy(false)
            self.reducer.addNotice(.info, "Abgebrochen.")
            self.state = .ready
            self.turnStarted = nil
            self.publish()
        }
    }

    func setModel(_ value: String) {
        defaults.set(value, forKey: Self.modelKey)
        selectedModel = value
        guard isRunning else { return }
        requestCounter += 1
        let id = "model-\(requestCounter)"
        reducer.expect(id, "set_model")
        write(CCOutgoing.control(id, ["subtype": "set_model", "model": value.isEmpty ? NSNull() as Any : value as Any]))
    }

    func setPermissionMode(_ value: String) {
        guard ["default", "acceptEdits", "plan"].contains(value) else { return }
        defaults.set(value, forKey: Self.modeKey)
        permissionMode = value
        guard isRunning else { return }
        requestCounter += 1
        let id = "mode-\(requestCounter)"
        reducer.expect(id, "set_permission_mode")
        write(CCOutgoing.control(id, ["subtype": "set_permission_mode", "mode": value]))
    }

    // MARK: permissions

    func answer(_ p: CCPermission, allow: Bool, always: Bool = false, message: String? = nil) {
        guard p.state == .pending else { return }
        if allow {
            write(CCOutgoing.allow(p.requestID, inputJSON: p.inputJSON, suggestionsJSON: always ? p.suggestionsJSON : nil))
            reducer.resolvePermission(p.requestID, always ? .allowedAlways : .allowed)
            if p.toolName == "ExitPlanMode" && permissionMode == "plan" {
                permissionMode = "default"; defaults.set("default", forKey: Self.modeKey)
            }
        } else {
            let text = message ?? (p.toolName == "ExitPlanMode" ? "Der Nutzer möchte den Plan noch ändern. Warte auf seine Hinweise." : "Der Nutzer hat diese Aktion abgelehnt.")
            write(CCOutgoing.deny(p.requestID, message: text))
            reducer.resolvePermission(p.requestID, .denied)
        }
        publish()
    }

    /// Answers for AskUserQuestion go back as the tool's input with an "answers" map, as the SDK does.
    func answer(_ p: CCPermission, questions answers: [String: String]) {
        guard p.state == .pending, var input = CCJSON.object(p.inputJSON) else { return }
        input["answers"] = answers
        write(CCOutgoing.allow(p.requestID, inputJSON: p.inputJSON, updatedInput: input))
        reducer.resolvePermission(p.requestID, .allowed)
        publish()
    }

    // MARK: saved sessions

    func open(_ url: URL) {
        guard CCTranscript.inside(url, root: Self.transcriptRoot) else { return }
        if url.deletingPathExtension().lastPathComponent.lowercased() == sessionID?.lowercased() { closeViewer(); return }
        let root = Self.transcriptRoot
        viewing = url
        viewingItems = []
        Task {
            let items = await Task.detached { (try? CCTranscript.load(url, root: root))?.items ?? [] }.value
            if viewing == url { viewingItems = items }
        }
    }
    func closeViewer() { viewing = nil; viewingItems = [] }

    enum ResumeOutcome { case resumed, nextLaunch, invalid }
    /// Continue a saved session: right away if Claude Code has not started in this launch, else at the next launch.
    func resume(_ url: URL) -> ResumeOutcome {
        let id = url.deletingPathExtension().lastPathComponent
        guard UUID(uuidString: id) != nil, CCTranscript.inside(url, root: Self.transcriptRoot) else { return .invalid }
        if !hasStarted || isFailed {
            reducer.reset()
            if let loaded = try? CCTranscript.load(url, root: Self.transcriptRoot) {
                reducer.restore(loaded.items)
            }
            sessionID = id.lowercased()
            defaults.set(id.lowercased(), forKey: Self.resumeKey)
            closeViewer()
            publish()
            return .resumed // starts with --resume on the first message
        }
        defaults.set(id.lowercased(), forKey: Self.resumeKey)
        return .nextLaunch
    }

    // MARK: plumbing

    private func write(_ line: String?) {
        guard let line, terminal.started else { return }
        terminal.send(line)
    }

    private func drain() {
        let lines = inbox.take()
        guard !lines.isEmpty else { return }
        var finished: Bool?
        for line in lines {
            for event in reducer.ingest(line: line) {
                switch event {
                case .sessionStarted(let id): sessionID = id
                case .modelChanged(let m): activeModel = m
                case .models(let list): models = list
                case .permissionModeChanged(let m): if ["default", "acceptEdits", "plan", "bypassPermissions"].contains(m) { permissionMode = m }
                case .permissionAsked:
                    notify("Freigabe nötig", "Claude Code wartet auf deine Entscheidung.", key: "permission")
                case .turnFinished(let ok): finished = ok
                }
            }
        }
        if state == .starting { state = reducer.busy ? .working : .ready }
        if let ok = finished {
            state = .ready
            turnStarted = nil
            notify(ok ? "Antwort fertig" : "Antwort mit Fehler", ok ? "Claude Code ist fertig." : "Öffne ClaudeDEV für Details.", key: "done")
            endBackgroundTask()
        }
        publish()
    }

    private func publish() {
        if items != reducer.items { items = reducer.items }
        if retrying != reducer.retrying { retrying = reducer.retrying }
        if !reducer.model.isEmpty, activeModel != reducer.model { activeModel = reducer.model }
    }

    static func mediaType(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        default: return "image/jpeg"
        }
    }

    // MARK: background and notifications

    func configure() {
        UNUserNotificationCenter.current().delegate = self
        refreshPermission()
    }
    func refreshPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            DispatchQueue.main.async { self.notificationPermission = ok ? "Erlaubt" : "Nicht erlaubt" }
        }
    }
    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async { self.defaults.set(ok, forKey: "claudedev.notifications"); self.refreshPermission() }
        }
    }
    func background(_ isBackground: Bool) {
        backgrounded = isBackground
        guard isBackground else { endBackgroundTask(); refreshPermission(); return }
        guard state == .working, bgTask == .invalid else { return }
        // Foundry's KeepAlive (if switched on) keeps the process going; this only asks iOS for the usual extra minutes.
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "ClaudeDEV Antwort") { [weak self] in
            DispatchQueue.main.async { self?.endBackgroundTask() }
        }
    }
    private func endBackgroundTask() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }
    func reportBuild(ok: Bool, importing: Bool = false) {
        let title = importing ? (ok ? "GitHub-Import fertig" : "GitHub-Import fehlgeschlagen") : (ok ? "Build erfolgreich" : "Build fehlgeschlagen")
        notify(title, "Details im Build-Center.", key: "build")
    }
    private var lastNotice = ""
    private var lastNoticeDate = Date.distantPast
    private func notify(_ title: String, _ body: String, key: String) {
        guard backgrounded, defaults.bool(forKey: "claudedev.notifications"),
              lastNotice != key || Date().timeIntervalSince(lastNoticeDate) > 10 else { return }
        lastNotice = key; lastNoticeDate = Date()
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default; c.threadIdentifier = "claudedev.chat"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .devOpenSession, object: nil)
            completionHandler()
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }
}

/// Thread-safe line collector between the program's output thread and the main thread.
final class Inbox: @unchecked Sendable {
    private let lock = NSLock()
    private var splitter = CCLineSplitter()
    private var lines: [Data] = []
    private var scheduled = false
    var onReady: (() -> Void)?
    func add(_ data: Data) {
        lock.lock()
        let got = splitter.feed(data)
        lines += got.filter { $0.first == UInt8(ascii: "{") }
        let ask = !lines.isEmpty && !scheduled
        if ask { scheduled = true }
        let ready = onReady
        lock.unlock()
        // At most ~25 UI updates a second while text streams in.
        if ask { DispatchQueue.global().asyncAfter(deadline: .now() + 0.04) { ready?() } }
    }
    func take() -> [Data] {
        lock.lock(); defer { lock.unlock() }
        let out = lines
        lines = []
        scheduled = false
        return out
    }
}

extension Notification.Name {
    static let devOpenSession = Notification.Name("claudedev.openSession")
}

/// A small Keychain wrapper (this device only) for the optional sign-in token.
enum DEVKeychain {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "claudedev", kSecAttrAccount as String: account]
    }
    static func read(_ account: String) -> String? {
        var q = query(account), out: CFTypeRef?
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    @discardableResult static func write(_ account: String, _ value: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return true }
        var q = query(account)
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// Path checks kept for the workspace and build views.
enum DEVTranscript {
    static func inside(_ file: URL, root: URL) -> Bool { CCTranscript.inside(file, root: root) }
}
