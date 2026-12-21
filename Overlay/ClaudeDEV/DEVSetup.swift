import SwiftUI
import UIKit

@MainActor
struct DEVSetupView: View {
    @ObservedObject private var runtime = DEVSession.shared
    @ObservedObject private var apps = MacAppsStore.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @AppStorage("claudedev.notifications") private var notifications = false
    @AppStorage("terminal.arguments") private var arguments = ""
    @State private var showApps = false
    @State private var showSystem = false
    @State private var showGitHub = false
    @State private var toolchain = false
    var body: some View {
        Form {
            Section("Auf diesem iPhone") {
                LabeledContent("JIT", value: JITBootstrap.ready ? "Aktiv" : "Nicht aktiv")
                if !JITBootstrap.ready { Button("JIT aktivieren") { jit.enable() } }
                LabeledContent("Claude Code", value: apps.apps.contains { $0.canRun && URL(fileURLWithPath: $0.executable).lastPathComponent.lowercased().hasPrefix("claude") } ? "Importiert" : "Fehlt")
                Button("Mac Apps verwalten") { showApps = true }
                LabeledContent("Toolchain-Shell", value: toolchain ? "Vorhanden" : "Nicht erkannt")
                Text("Lege deine kompatible Toolchain in Dateien → ClaudeDEV → Projects → Toolchain. Die Shell-Prüfung bestätigt nicht, dass der gesamte iOS-SDK funktioniert.").font(.caption).foregroundStyle(.secondary)
                Button("Erneut prüfen") { reload() }
            }
            Section("Benachrichtigungen") {
                Toggle("Sitzungsereignisse", isOn: $notifications)
                    .onChange(of: notifications) { enabled in if enabled { runtime.requestNotifications() } }
                LabeledContent("iOS-Berechtigung", value: runtime.notificationPermission)
                Text("Lokale Meldungen bei Antwortende, Freigaben und Prozessende. Kein echter Server-Push, wenn iOS die App beendet oder vollständig suspendiert hat.").font(.caption).foregroundStyle(.secondary)
                Button("iOS-Einstellungen öffnen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Section("Claude Code") {
                TextField("Startargumente (optional)", text: $arguments).autocorrectionDisabled().textInputAutocapitalization(.never).disabled(TerminalSession.shared.started)
                Text("Beim Tippen startet Claude Code im Chat. Für die Anmeldung oder Sonderfälle öffne das Terminal über •••. Eigene Startargumente werden nur beim ausdrücklichen Start verwendet. Eigene --settings können die Rückmeldungen deaktivieren.").font(.caption).foregroundStyle(.secondary)
                Button("GitHub-Verbindung verwalten") { showGitHub = true }
                LabeledContent("Sitzungsstatus", value: runtime.phase.rawValue)
                if !runtime.exitMessage.isEmpty { Text(runtime.exitMessage).font(.caption).textSelection(.enabled) }
            }
            Section("System") {
                Button("Foundry-Runtime-Einstellungen") { showSystem = true }
                Text("ClaudeDEV 0.3.0 · unabhängige Oberfläche auf Foundry 0.4.0 (GPL). Keine offizielle Anthropic-App.").font(.caption).foregroundStyle(.secondary)
            }
        }.scrollContentBackground(.hidden).background(DEVStyle.canvas).navigationTitle("Einrichtung").tint(DEVStyle.accent)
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
        runtime.refreshPermission()
        toolchain = FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path)
    }
}
