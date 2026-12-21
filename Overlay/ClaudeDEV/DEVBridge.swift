import Foundation
import SwiftUI
import UIKit

@MainActor
final class DEVBridge: ObservableObject {
    enum Request: Equatable {
        case message(String), newChat, resume(String), model
        var wire: String {
            switch self {
            case .message(let text): return text
            case .newChat: return "/clear"
            case .resume(let id): return "/resume " + id
            case .model: return "/model"
            }
        }
        var isMessage: Bool {
            if case .message = self { return true }
            return false
        }
    }
    private enum Step { case starting, echo, submitted }
    private struct Job {
        var request: Request
        var phase: Step
        var deadline: TimeInterval
        let receipt: Int
        let starts: Int
        var session: String?
    }
    @Published private(set) var progress = ""
    @Published private(set) var notice = ""
    @Published private(set) var ready = false
    @Published private(set) var needsAction = false
    @Published private(set) var delivered = 0
    @Published private(set) var switched = 0
    @Published private(set) var panelTitle = "Sitzung prüfen"
    @Published private(set) var panel = false
    private let cli = TerminalSession.shared
    private let session = DEVSession.shared
    private var queue: Job?
    private var launched: TimeInterval?
    private var stableSince: TimeInterval?
    private var echoSince: TimeInterval?
    private var managed = false
    private var previousIDs = Set<String>()
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var sending: Bool { queue != nil }
    var inspecting: Bool { queue?.phase == .echo }
    var inReview: Bool { !notice.isEmpty }
    var canSubmit: Bool { !sending && !inReview && !needsAction && !session.processExited && session.phase != .working && session.phase != .waiting }
    func start(_ app: MacApp, arguments: String) {
        guard !cli.started, !session.processExited, JITBootstrap.ready,
              !DEVBuildStore.shared.busy, henge_tl_ran_program() == 0 else { return }
        session.launching()
        managed = true
        launched = now
        cli.resize(cols: 64, rows: 45)
        cli.start(app, arguments: arguments)
        progress = "Claude Code startet …"
    }
    private func snapshot() -> DEVPrompt { cli.read { DEVPrompt($0) } }
    private func idle(_ p: DEVPrompt) -> Bool {
        guard !session.processExited, cli.started, managed || session.eventsConnected,
              session.phase != .working, session.phase != .waiting else { return false }
        return p.idle
    }
    func begin(_ request: Request, entries: [DEVEntry]) {
        guard canSubmit, cli.started else { return }
        if case .resume(let id) = request, UUID(uuidString: id) == nil { return }
        let p = snapshot()
        if !p.idle && (p.mode != .unknown || launched == nil) {
            fail("Die Eingabe ist belegt oder ein Dialog ist offen. Bitte prüfe die Sitzung.")
            return
        }
        previousIDs = Set(entries.map(\.id))
        queue = Job(request: request, phase: .starting, deadline: now + 18, receipt: session.receipt, starts: session.sessionStarts, session: session.sessionID)
        progress = "Warte auf die Eingabe …"
        ready = false
        tick()
    }
    func review() { notice = ""; stableSince = nil }
    func cancel() {
        guard let job = queue else { return }
        if job.phase == .starting { finish() }
        else { fail("Übertragung unterbrochen. Prüfe vor dem erneuten Senden die Sitzung.") }
    }
    func leave() {
        stableSince = nil
        if let job = queue, job.phase != .submitted { cancel() }
    }
    private func finish() {
        queue = nil
        previousIDs.removeAll()
        session.cancelExpectation()
        echoSince = nil
        progress = ""
        stableSince = nil
    }
    private func fail(_ message: String) {
        finish()
        notice = message
        ready = false
    }
    func tick() {
        guard cli.started else { return }
        if let job = queue, job.request.isMessage, session.receipt > job.receipt {
            delivered += 1
            finish()
        }
        if session.processExited {
            if queue != nil { fail("Claude Code wurde beendet. Die Übertragung ist unbestätigt.") }
            if !progress.isEmpty { progress = "" }
            if ready { ready = false }
            return
        }
        let p = snapshot()
        session.observeEditor(p)
        if idle(p) {
            if stableSince == nil { stableSince = now }
            launched = nil
        } else { stableSince = nil }
        let settled = stableSince.map { now - $0 >= 0.18 } ?? false
        let available = settled && !sending && !inReview
        if ready != available { ready = available }
        let isAction = p.mode == .picker || p.mode == .question || session.phase == .waiting ||
            (p.mode == .editor && !p.idle && queue == nil && session.phase != .working) ||
            (p.mode == .unknown && queue == nil && (launched.map { now - $0 > 6 } ?? true) && session.phase != .working)
        if needsAction != isAction { needsAction = isAction }
        if queue == nil {
            if (isAction || p.idle) && !progress.isEmpty { progress = "" }
            return
        }
        guard var job = queue else { return }
        if job.phase == .submitted && !job.request.isMessage {
            switch job.request {
            case .model:
                if p.mode == .picker || p.mode == .question || (p.mode == .unknown && !p.lines.isEmpty) {
                    panelTitle = "Modell auswählen"
                    panel = true
                    finish()
                    return
                }
            case .newChat, .resume:
                if session.sessionStarts > job.starts {
                    if case .resume(let id) = job.request, session.sessionID?.lowercased() != id {
                        fail("Claude Code hat eine andere Sitzung geöffnet. Bitte prüfe den Verlauf.")
                    } else { switched += 1; finish() }
                    return
                }
                if p.mode == .picker || p.mode == .question {
                    panelTitle = "Sitzung auswählen"
                    panel = true
                    finish()
                    return
                }
            case .message: break
            }
        }
        guard now < job.deadline else {
            if job.phase == .starting { fail("Claude Code ist noch nicht bereit. Prüfe Anmeldung und Sitzung.") }
            else if job.phase == .echo { fail("Der Text wurde nicht sicher erkannt. Es wurde kein Return gesendet. Prüfe die Eingabe.") }
            else { fail("Keine Bestätigung erhalten. Prüfe die Sitzung, bevor du erneut sendest.") }
            return
        }
        switch job.phase {
        case .starting:
            if isAction || session.phase == .working || (job.session != nil && job.session != session.sessionID) {
                fail("Die Sitzung hat sich geändert. Es wurde nichts gesendet.")
                return
            }
            guard settled, idle(p), UIApplication.shared.applicationState == .active else { return }
            let text = job.request.wire
            if (text.contains("\n") || text.contains("\t") || text.contains("\r")) && !p.bracketed {
                fail("Mehrzeiliger Text wird in dieser Sitzung nicht sicher unterstützt.")
                return
            }
            job.session = session.sessionID
            job.phase = .echo
            job.deadline = now + 5
            queue = job
            progress = "Eingabe wird geprüft …"
            if job.request.isMessage { cli.paste(text) } else { cli.send(text) }
        case .echo:
            guard job.session == session.sessionID, session.phase != .working, session.phase != .waiting,
                  UIApplication.shared.applicationState == .active else { cancel(); return }
            guard p.echoes(job.request.wire) else { echoSince = nil; return }
            if echoSince == nil { echoSince = now; return }
            guard now - (echoSince ?? now) >= 0.12, snapshot().echoes(job.request.wire) else { return }
            if job.request.isMessage { session.expect(job.request.wire, previous: previousIDs) }
            job.phase = .submitted
            job.deadline = now + 12
            queue = job
            progress = "Warte auf Bestätigung …"
            cli.send("\r")
        case .submitted: break
        }
    }
    func showPanel() {
        guard !sending else { return }
        panelTitle = session.phase == .waiting ? "Anfrage prüfen" : "Sitzung prüfen"
        panel = true
    }
    func dismissPanel() { panel = false; tick() }
}
