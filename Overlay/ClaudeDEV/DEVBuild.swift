import SwiftUI
import UIKit

@MainActor
final class DEVBuildStore: ObservableObject {
    static let shared = DEVBuildStore()
    enum Status: String { case idle = "Bereit", running = "Läuft", success = "Erfolgreich", failure = "Fehlgeschlagen", interrupted = "Unterbrochen" }
    @Published private(set) var status: Status = .idle
    @Published private(set) var output = ""
    @Published private(set) var job = ""
    private let defaults = UserDefaults.standard
    private var bg = UIBackgroundTaskIdentifier.invalid
    private init() {
        if defaults.bool(forKey: "claudedev.build.running") {
            status = .interrupted
            job = defaults.string(forKey: "claudedev.build.job") ?? "Letzter Auftrag"
            output = "Die vorherige App-Instanz wurde beendet. Das Build-Ergebnis ist unbekannt. Prüfe Shared und starte den Auftrag bei Bedarf neu."
            defaults.set(false, forKey: "claudedev.build.running")
        }
    }
    var busy: Bool { status == .running }
    func start(project: URL, command: String?) {
        guard !busy, JITBootstrap.ready,
              !TerminalSession.shared.started,
              DEVTranscript.inside(project, root: TerminalSession.projects),
              ProjectTools.projects(in: TerminalSession.projects).contains(project),
              FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path) else { return }
        job = (command == nil ? "Build" : "Tests") + " · " + project.lastPathComponent
        status = .running; output = command.map { "$ " + $0 } ?? "Build läuft …"
        defaults.set(job, forKey: "claudedev.build.job")
        defaults.set(true, forKey: "claudedev.build.running")
        if let command {
            DevTools.call("run_command", ["command": command, "folder": project.lastPathComponent, "timeout_seconds": 1800]) { ok, result in
                self.complete(ok, result: result)
            }
        } else {
            DevTools.call("build", ["project": project.lastPathComponent]) { ok, result in
                self.complete(ok, result: result)
            }
        }
    }
    func importRepo(_ repo: String, ref: String, folder: String) {
        guard !busy, JITBootstrap.ready, !TerminalSession.shared.started,
              FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path),
              repo.range(of: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              folder.range(of: "^[A-Za-z0-9_-][A-Za-z0-9._-]{0,79}$", options: .regularExpression) != nil,
              !["toolchain", "toolkit", "screenshots", "attachments"].contains(folder.lowercased()) else { return }
        let target = TerminalSession.projects.appendingPathComponent(folder)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        job = "GitHub-Import · " + repo
        status = .running; output = "Repository wird geladen …"
        defaults.set(job, forKey: "claudedev.build.job")
        defaults.set(true, forKey: "claudedev.build.running")
        var args: [String: Any] = ["repo": repo, "folder": folder]
        if !ref.isEmpty { args["ref"] = ref }
        DevTools.call("github_download", args) { ok, result in
            self.complete(ok, result: result, importing: true)
        }
    }
    private func complete(_ ok: Bool, result: String, importing: Bool = false) {
        status = ok ? .success : .failure
        output = result.count > 180_000 ? "… (Ausgabe gekürzt)\n" + String(result.suffix(180_000)) : result
        defaults.set(false, forKey: "claudedev.build.running")
        ClaudeEngine.shared.reportBuild(ok: ok, importing: importing)
        finishBackground()
    }
    func background(_ isBackground: Bool) {
        if !isBackground { finishBackground(); return }
        guard busy, bg == .invalid else { return }
        bg = UIApplication.shared.beginBackgroundTask(withName: "ClaudeDEV build") { [weak self] in
            DispatchQueue.main.async { self?.finishBackground() }
        }
    }
    private func finishBackground() {
        guard bg != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bg); bg = .invalid
    }
}

@MainActor
struct DEVBuildView: View {
    @ObservedObject private var build = DEVBuildStore.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @Environment(\.dismiss) private var dismiss
    @State private var projects: [URL] = []
    @State private var project: URL?
    @State private var command = ""
    @State private var confirmTests = false
    private var toolchain: Bool { FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path) }
    private var ready: Bool { project != nil && toolchain && JITBootstrap.ready && !TerminalSession.shared.started && !build.busy }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Toolchain", systemImage: "hammer").font(.headline)
                        LabeledContent("JIT", value: JITBootstrap.ready ? "Aktiv" : "Fehlt")
                        LabeledContent("Shell", value: toolchain ? "Erkannt" : "Fehlt")
                        if !JITBootstrap.ready { Button("JIT aktivieren") { jit.enable() } }
                        if !toolchain { Text("Kopiere deine Toolchain in ClaudeDEV/Projects/Toolchain.").font(.caption).foregroundStyle(.secondary) }
                        if TerminalSession.shared.started { Text("Für einen separaten Build starte die App neu, oder baue im bereits geöffneten Claude-Code-Terminal.").font(.caption).foregroundStyle(.secondary) }
                    }.devCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Projekt", selection: $project) {
                            Text("Auswählen").tag(URL?.none)
                            ForEach(projects, id: \.self) { Text($0.lastPathComponent).tag(Optional($0)) }
                        }.disabled(build.busy)
                        if projects.isEmpty {
                            Text("Es werden Foundry-Projekte mit einer gültigen Projektkonfiguration angezeigt.").font(.caption).foregroundStyle(.secondary)
                        }
                        Button {
                            if let project { build.start(project: project, command: nil) }
                        } label: { Label("IPA bauen", systemImage: "hammer.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).disabled(!ready)
                        TextField("Testbefehl (z. B. make test)", text: $command).font(.system(.subheadline, design: .monospaced))
                            .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                        Button { confirmTests = true } label: { Label("Testbefehl ausführen", systemImage: "play.circle").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).disabled(!ready || command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.devCard()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            if build.busy { ProgressView() } else { Image(systemName: build.status == .success ? "checkmark.circle.fill" : build.status == .failure ? "xmark.circle.fill" : "terminal") }
                            Text(build.status.rawValue).font(.headline)
                            Spacer()
                            if !build.output.isEmpty { ShareLink(item: build.output) { Image(systemName: "square.and.arrow.up") } }
                        }
                        if !build.job.isEmpty { Text(build.job).font(.caption).foregroundStyle(.secondary) }
                        Text(build.output.isEmpty ? "Noch kein Auftrag." : build.output)
                            .font(.system(.caption, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        if build.busy { Text("Vollständige Ausgabe nach Abschluss. Du kannst dieses Fenster schließen.").font(.caption).foregroundStyle(.secondary) }
                    }.devCard()
                }.padding(16)
            }.background(DEVStyle.canvas)
                .navigationTitle("Build-Center")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { Button { reload() } label: { Image(systemName: "arrow.clockwise") } }
                }
                .confirmationDialog("Testbefehl im Projekt ausführen?", isPresented: $confirmTests, titleVisibility: .visible) {
                    Button("Ausführen") { if let project { build.start(project: project, command: command) } }
                } message: { Text(command) }
                .onAppear { reload() }
        }.tint(DEVStyle.accent)
    }
    private func reload() {
        projects = ProjectTools.projects(in: TerminalSession.projects).filter { DEVTranscript.inside($0, root: TerminalSession.projects) }
        if project.map({ !projects.contains($0) }) ?? true { project = projects.first }
    }
}
