import SwiftUI
import UIKit

@MainActor
struct DEVSetupView: View {
    var openLogin: (() -> Void)? = nil
    @ObservedObject private var engine = ClaudeEngine.shared
    @ObservedObject private var apps = MacAppsStore.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("claudedev.notifications") private var notifications = false
    @AppStorage("claudedev.name") private var name = ""
    @State private var showApps = false
    @State private var showSystem = false
    @State private var showGitHub = false
    @State private var toolchain = false
    init(openLogin: (() -> Void)? = nil) { self.openLogin = openLogin }

    private var hasClaude: Bool { engine.claudeApp != nil }
    private var stateText: String {
        switch engine.state {
        case .idle: return "Startet mit der ersten Nachricht"
        case .starting: return "Startet …"
        case .ready: return "Bereit"
        case .working: return "Arbeitet"
        case .exited: return "Beendet"
        case .failed: return "Fehler"
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Claude Code", value: hasClaude ? "Importiert" : "Fehlt")
                if !hasClaude { Button("Claude Code hinzufügen") { showApps = true } }
                LabeledContent("JIT", value: JITBootstrap.ready ? "Aktiv" : "Aus")
                if !JITBootstrap.ready { Button("JIT aktivieren") { jit.enable() } }
                LabeledContent("Sitzung", value: stateText)
                if let id = engine.sessionID { LabeledContent("Sitzungs-ID", value: String(id.prefix(8))) }
                if let openLogin { Button("Anmelden bei Claude") { openLogin() } }
            } header: { Text("Zugang") } footer: {
                Text("Der Chat nutzt dein echtes Claude Code auf diesem iPhone, mit deinem eigenen Claude-Konto.")
            }

            Section {
                TextField("Dein Name (für die Begrüßung)", text: $name).textInputAutocapitalization(.words)
                Picker("Modell", selection: Binding(get: { engine.selectedModel }, set: { engine.setModel($0) })) {
                    ForEach(CCModels.choices(engine.models)) { Text($0.title).tag($0.id) }
                }
                Picker("Bestätigen", selection: Binding(get: { engine.permissionMode }, set: { engine.setPermissionMode($0) })) {
                    Text("Vor jeder Änderung fragen").tag("default")
                    Text("Dateiänderungen automatisch").tag("acceptEdits")
                    Text("Erst planen").tag("plan")
                }
            } header: { Text("Chat") } footer: {
                Text("„Erst planen“: Claude zeigt dir zuerst einen Plan und setzt ihn nach deinem OK um. Befehle im Terminal fragt Claude immer vorher.")
            }

            Section {
                Toggle("Mitteilungen", isOn: $notifications)
                    .onChange(of: notifications) { _, on in if on { engine.requestNotifications() } }
                LabeledContent("iOS erlaubt", value: engine.notificationPermission)
            } header: { Text("Benachrichtigungen") } footer: {
                Text("Wenn du die App verlässt, meldet sich ClaudeDEV, sobald eine Antwort fertig ist oder Claude eine Freigabe braucht. Das klappt nur, solange iOS die App weiterlaufen lässt.")
            }

            Section {
                Button("Mac Apps verwalten") { showApps = true }
                Button("GitHub verbinden") { showGitHub = true }
                LabeledContent("Toolchain", value: toolchain ? "Vorhanden" : "Nicht gefunden")
                Button("Foundry-Einstellungen") { showSystem = true }
            } header: { Text("Werkzeuge") } footer: {
                Text("Die Toolchain liegt in Dateien → ClaudeDEV → Projects → Toolchain.")
            }

            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                Text("ClaudeDEV ist eine unabhängige Oberfläche auf Basis von Foundry (GPL). Keine offizielle Anthropic-App.")
                    .font(.footnote).foregroundStyle(DEVStyle.muted)
            }
        }
        .scrollContentBackground(.hidden).background(DEVStyle.canvas)
        .navigationTitle("Einstellungen").navigationBarTitleDisplayMode(.inline)
        .toolbar { if openLogin != nil { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } } }
        .tint(DEVStyle.accent)
        .sheet(isPresented: $showApps, onDismiss: reload) { MacAppsView() }
        .sheet(isPresented: $showGitHub) {
            NavigationStack {
                ScrollView { GitHubConnector().padding() }
                    .navigationTitle("GitHub")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { showGitHub = false } } }
            }
        }
        .sheet(isPresented: $showSystem) { SettingsView() }
        .onAppear(perform: reload)
    }
    private func reload() {
        apps.reload()
        engine.refreshPermission()
        toolchain = FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path)
    }
}
