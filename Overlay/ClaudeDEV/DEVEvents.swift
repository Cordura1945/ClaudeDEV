import Foundation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class DEVSession: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = DEVSession()
    enum Phase: String, Codable {
        case setup = "Einrichtung", ready = "Bereit", working = "Arbeitet", waiting = "Eingabe nötig", finished = "Antwort beendet", exited = "Beendet", interrupted = "Unterbrochen"
    }
    @Published private(set) var phase: Phase = .setup
    @Published private(set) var transcript: URL?
    @Published private(set) var sessionID: String?
    @Published private(set) var eventsConnected = false
    @Published private(set) var receipt = 0
    @Published private(set) var sessionStarts = 0
    private var expected: (text: String, session: String?, previous: Set<String>)?
    private(set) var processExited = false
    private(set) var sawDialog = false
    @Published private(set) var exitMessage = ""
    @Published private(set) var notificationPermission = "Nicht abgefragt"
    private var bg = UIBackgroundTaskIdentifier.invalid
    private var lastNotice = ""
    private var lastNoticeDate = Date.distantPast
    private let defaults = UserDefaults.standard
    private var backgrounded = false
    private struct Checkpoint: Codable {
        let id: String?
        let path: String?
        let phase: Phase
    }
    private var checkpointURL: URL { TerminalSession.home.appendingPathComponent("claudedev-checkpoint.json") }
    private override init() {
        super.init()
        if let data = try? Data(contentsOf: checkpointURL),
           let saved = try? JSONDecoder().decode(Checkpoint.self, from: data) {
            sessionID = saved.id
            if let path = saved.path {
                let file = URL(fileURLWithPath: path)
                if DEVTranscript.inside(file, root: Self.transcriptRoot) { transcript = file }
            }
            phase = .interrupted
        }
    }
    static var transcriptRoot: URL { TerminalSession.home.appendingPathComponent(".claude/projects", isDirectory: true) }
    func launching() {
        sessionID = nil
        transcript = nil
        eventsConnected = false
        phase = .setup
    }
    func expect(_ text: String, previous: Set<String>) {
        expected = (text, sessionID, previous)
    }
    func cancelExpectation() { expected = nil }
    func observeTranscript(_ entries: [DEVEntry]) {
        guard let e = expected, e.session == nil || e.session == sessionID,
              let last = entries.last(where: { $0.kind == .user }),
              !e.previous.contains(last.id), DEVPrompt.matches(e.text, last.text) else { return }
        expected = nil
        receipt += 1
        if phase != .waiting && phase != .finished && phase != .exited {
            phase = .working
        }
    }
    func observeEditor(_ prompt: DEVPrompt) {
        if phase == .waiting {
            if prompt.mode == .picker || prompt.mode == .question || prompt.mode == .unknown { sawDialog = true }
            if sawDialog && prompt.mode == .busy { phase = .working; sawDialog = false }
            if sawDialog && prompt.idle { phase = .ready; sawDialog = false }
        } else if prompt.idle && !processExited && (phase == .setup || phase == .interrupted || phase == .exited) {
            phase = .ready
        }
    }
    func configure() {
        UNUserNotificationCenter.current().delegate = self
        refreshPermission()
    }
    func refreshPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.notificationPermission = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional ? "Erlaubt" : "Nicht erlaubt oder offen"
            }
        }
    }
    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            DispatchQueue.main.async {
                self.defaults.set(ok, forKey: "claudedev.notifications")
                self.refreshPermission()
            }
        }
    }
    func ended(_ message: String) {
        phase = .exited; eventsConnected = false
        processExited = true; expected = nil
        exitMessage = message; persist()
        notify("Claude Code beendet", "Öffne ClaudeDEV für den Prozessstatus.", key: "exit")
        finishBackground()
    }
    func accept(event: String, id: String?, path: String?, notificationType: String?, prompt: String?) {
        guard !processExited else { return }
        if event != "SessionStart", let id, let current = sessionID, id != current,
           event != "UserPromptSubmit" { return }
        if let id, UUID(uuidString: id) != nil { sessionID = id }
        if event == "SessionStart" { transcript = nil; sessionStarts += 1; sawDialog = false }
        if let path {
            let file = URL(fileURLWithPath: path)
            // Do not open arbitrary files named by the hook payload.
            if file.pathExtension == "jsonl", DEVTranscript.inside(file, root: Self.transcriptRoot) { transcript = file }
        }
        eventsConnected = true
        switch event {
        case "SessionStart": phase = .ready
        case "UserPromptSubmit":
            if let e = expected, let prompt, (e.session == nil || e.session == sessionID),
               DEVPrompt.matches(e.text, prompt) {
                expected = nil
                receipt += 1
            }
            phase = .working
        case "PermissionRequest":
            phase = .waiting
            notify("Freigabe erforderlich", "Öffne die Sitzung, um die Anfrage zu prüfen.", key: "input")
        case "Notification":
            if notificationType == "idle_prompt" && phase == .working { phase = .ready }
            if ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(notificationType ?? "") {
                phase = .waiting
                notify("Claude Code wartet", "In der Sitzung ist möglicherweise eine Eingabe nötig.", key: "input")
            }
        case "Stop":
            phase = .finished
            notify("Antwort beendet", "Claude Code hat diesen Antwortdurchlauf beendet. Prüfe das Ergebnis in der App.", key: "stop")
        case "SessionEnd": phase = .exited; eventsConnected = false
        default: break
        }
        persist()
    }
    func background(_ isBackground: Bool) {
        backgrounded = isBackground
        if !isBackground { finishBackground(); refreshPermission(); return }
        persist()
        guard phase == .working || phase == .waiting, bg == .invalid else { return }
        bg = UIApplication.shared.beginBackgroundTask(withName: "ClaudeDEV checkpoint") { [weak self] in
            DispatchQueue.main.async {
                self?.persist()
                self?.finishBackground()
            }
        }
    }
    private func finishBackground() {
        guard bg != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bg)
        bg = .invalid
    }
    private func persist() {
        let value = Checkpoint(id: sessionID, path: transcript?.path, phase: phase)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: TerminalSession.home, withIntermediateDirectories: true)
        try? data.write(to: checkpointURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func reportBuild(ok: Bool, importing: Bool = false) {
        let title = importing ? (ok ? "GitHub-Import abgeschlossen" : "GitHub-Import fehlgeschlagen") : (ok ? "Build oder Tests erfolgreich" : "Build oder Tests fehlgeschlagen")
        notify(title, "Prüfe die tatsächliche Ausgabe im Build-Center.", key: "build")
    }
    private func notify(_ title: String, _ body: String, key: String) {
        guard backgrounded, defaults.bool(forKey: "claudedev.notifications"),
              lastNotice != key || Date().timeIntervalSince(lastNoticeDate) > 15 else { return }
        lastNotice = key; lastNoticeDate = Date()
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        content.threadIdentifier = "claudedev.session"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .devOpenSession, object: nil)
            completionHandler()
        }
    }
}

extension Notification.Name {
    static let devOpenSession = Notification.Name("claudedev.openSession")
}

enum DEVHooks {
    static let names = ["SessionStart", "UserPromptSubmit", "PermissionRequest", "Notification", "Stop", "SessionEnd"]
    static func settings(port: UInt16, secret: String, home: URL) -> URL? {
        let url = home.appendingPathComponent("claudedev-runtime-hooks.json")
        let hook: [String: Any] = ["type": "http", "url": "http://127.0.0.1:\(port)/claudedev/events", "headers": ["Authorization": "Bearer \(secret)"], "timeout": 3]
        let hooks = Dictionary(uniqueKeysWithValues: names.map { ($0, [["hooks": [hook]]]) })
        guard let data = try? JSONSerialization.data(withJSONObject: ["hooks": hooks]) else { return nil }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return url
        } catch { try? FileManager.default.removeItem(at: url); return nil }
    }
    static func receive(_ value: [String: Any]) -> Bool {
        guard let name = value["hook_event_name"] as? String, names.contains(name) else { return false }
        let id = value["session_id"] as? String
        let path = value["transcript_path"] as? String
        let type = value["notification_type"] as? String
        let prompt = name == "UserPromptSubmit" ? value["prompt"] as? String : nil
        DispatchQueue.main.async { DEVSession.shared.accept(event: name, id: id, path: path, notificationType: type, prompt: prompt) }
        return true
    }
}
