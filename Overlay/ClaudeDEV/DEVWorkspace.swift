import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct DEVWorkspaceView: View {
    /// Folders in Projects that are not projects.
    nonisolated static let reserved: Set<String> = ["Toolchain", "Toolkit", "Screenshots", "Attachments"]
    @State private var folders: [URL] = []
    @State private var projectName = ""
    @State private var create = false
    @State private var error = ""
    @State private var showBuild = false
    @State private var showImport = false
    @ObservedObject private var build = DEVBuildStore.shared
    @State private var showShared = false
    @State private var sharedFiles: [URL] = []
    @ObservedObject private var runtime = ClaudeEngine.shared
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Arbeitsbereich").font(.largeTitle.weight(.semibold))
                        Spacer()
                        Button { create = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Ordner erstellen")
                    }
                    Text("Lokale Dateien und Projekte").font(.subheadline).foregroundStyle(.secondary)
                    Button { showBuild = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "hammer.fill").font(.title2).foregroundStyle(DEVStyle.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Build & Tests").font(.headline)
                                Text("Foundry-Toolchain · echte Build-Ausgabe").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.devCard()
                    }.buttonStyle(.plain)
                    
                    if TerminalSession.shared.started {
                        Text("Solange Claude Code läuft, starte Builds über die Sitzung, um parallele Toolchain-Aufrufe zu vermeiden.").font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        sharedFiles = ((try? FileManager.default.contentsOfDirectory(at: Sharing.folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []).filter {
                            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true && DEVTranscript.inside($0, root: Sharing.folder)
                        }
                        showShared = true
                    } label: {
                        HStack { Label("Build-Ergebnisse & Dateien", systemImage: "shippingbox"); Spacer(); Image(systemName: "chevron.right") }.devCard()
                    }.buttonStyle(.plain)
                    Button { showImport = true } label: {
                        HStack { Label("GitHub-Repository importieren", systemImage: "arrow.down.to.line"); Spacer(); Image(systemName: "chevron.right") }.devCard()
                    }.buttonStyle(.plain)
                    Text("Projekte").font(.headline).padding(.top, 8)
                    if folders.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Noch keine Projekte", systemImage: "folder").font(.headline)
                            Text("Erstelle einen Ordner oder kopiere ein Projekt in Dateien → ClaudeDEV → Projects. GitHub-Repositories kannst du über Claude Code mit github_download holen.").font(.subheadline).foregroundStyle(.secondary)
                            Button("Ordner erstellen") { create = true }.font(.subheadline.weight(.semibold))
                        }.devCard()
                    }
                    ForEach(folders, id: \.self) { folder in
                        NavigationLink { DEVFilesView(root: folder) } label: {
                            HStack {
                                Image(systemName: "folder.fill").font(.title2).foregroundStyle(DEVStyle.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(folder.lastPathComponent).font(.headline).lineLimit(1)
                                    Text(FileManager.default.fileExists(atPath: folder.appendingPathComponent("henge-project.json").path) ? "Foundry-Projekt" : "Projektordner").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }.devCard()
                        }.buttonStyle(.plain)
                    }
                }.padding(16)
            }.background(DEVStyle.canvas)
                .navigationTitle("Projekte").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { reload() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Aktualisieren") } }
                .alert("Neuer Projektordner", isPresented: $create) {
                    TextField("Projektname", text: $projectName)
                    Button("Erstellen") { makeFolder() }
                    Button("Abbrechen", role: .cancel) {}
                }
                .alert("Projekt", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") { error = "" } } message: { Text(error) }
                .sheet(isPresented: $showImport, onDismiss: reload) { DEVImportView() }
                .sheet(isPresented: $showBuild) {
                    DEVBuildView()
                }
                .sheet(isPresented: $showShared) {
                    NavigationStack {
                        List {
                            ForEach(sharedFiles, id: \.self) { file in
                                ShareLink(item: file) { Label(file.lastPathComponent, systemImage: "square.and.arrow.up") }
                            }
                            if sharedFiles.isEmpty { ContentUnavailableView("Noch keine Ergebnisse", systemImage: "shippingbox") }
                        }.navigationTitle("Shared")
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { showShared = false } } }
                    }
                }
                .onAppear { reload() }
                .onChange(of: build.status) { _ in reload() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in reload() }
        }.tint(DEVStyle.accent)
    }
    private func reload() {
        let root = TerminalSession.projects
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        folders = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { url in
                guard !Self.reserved.contains(url.lastPathComponent),
                      DEVTranscript.inside(url, root: root),
                      let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
                return v.isDirectory == true && v.isSymbolicLink != true
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    private func makeFolder() {
        let name = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80, !name.hasPrefix("."), !name.contains("/"), !name.contains("\\"), !Self.reserved.contains(name) else { error = "Ungültiger oder reservierter Ordnername."; return }
        let url = TerminalSession.projects.appendingPathComponent(name, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: url.path) else { error = "Der Ordner existiert bereits."; return }
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false); projectName = ""; reload() }
        catch { self.error = error.localizedDescription }
    }
}

@MainActor
private struct DEVFilesView: View {
    let root: URL
    @State private var files: [URL] = []
    @State private var search = ""
    var body: some View {
        List {
            ForEach(files.filter { search.isEmpty || relative($0).localizedCaseInsensitiveContains(search) }, id: \.self) { file in
                NavigationLink { DEVEditorView(root: root, file: file) } label: {
                    Label { Text(relative(file)).font(.subheadline.monospaced()).lineLimit(2) } icon: { Image(systemName: "doc.text").foregroundStyle(DEVStyle.accent) }
                }
            }
            if files.isEmpty { ContentUnavailableView("Keine Textdateien gefunden", systemImage: "doc.text") }
        }.searchable(text: $search, prompt: "Dateien durchsuchen")
            .navigationTitle(root.lastPathComponent)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { reload() } label: { Image(systemName: "arrow.clockwise") } } }
            .onAppear { reload() }
    }
    private func relative(_ url: URL) -> String {
        String(url.path.dropFirst(root.path.count + 1))
    }
    private func reload() {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var result: [URL] = []
        while let f = enumerator?.nextObject() as? URL, result.count < 600 {
            guard DEVTranscript.inside(f, root: root), let v = try? f.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]), v.isSymbolicLink != true else { enumerator?.skipDescendants(); continue }
            if v.isDirectory == true {
                if ["build", "out", "DerivedData", "node_modules", "vendor"].contains(f.lastPathComponent) { enumerator?.skipDescendants() }
                continue
            }
            if v.isRegularFile == true, (v.fileSize ?? 1_000_001) <= 1_000_000 { result.append(f) }
        }
        files = result.sorted { $0.path < $1.path }
    }
}

@MainActor
private struct DEVEditorView: View {
    let root: URL
    let file: URL
    @ObservedObject private var runtime = ClaudeEngine.shared
    @ObservedObject private var build = DEVBuildStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var content = ""
    @State private var original = ""
    @State private var loaded = false
    @State private var error = ""
    @State private var diff = false
    @State private var cursor = (line: 1, column: 1)
    @State private var goToLine: Int?
    @State private var showFind = false
    @State private var discard = false
    private var changed: Bool { content != original }
    private var canEdit: Bool { !build.busy && (!TerminalSession.shared.started || runtime.isExited) }
    var body: some View {
        VStack(spacing: 0) {
            if loaded {
                if !canEdit { Text("Nur lesen, solange Claude Code läuft.").font(.caption).foregroundStyle(.secondary).padding(8) }
                CodeEditorView(text: $content, language: file.pathExtension, cursor: $cursor, goToLine: $goToLine, showFind: $showFind, searchTerm: nil)
                    .allowsHitTesting(canEdit)
                HStack {
                    Text("Z \(cursor.line) · S \(cursor.column)").font(.caption.monospacedDigit())
                    Spacer()
                    Text(changed ? "Ungespeichert" : "Gespeichert").font(.caption).foregroundStyle(changed ? DEVStyle.amber : .secondary)
                }.padding(12).background(DEVStyle.surface)
            } else {
                ContentUnavailableView("Datei nicht geöffnet", systemImage: "doc.questionmark", description: Text(error.isEmpty ? "Lade Datei …" : error))
            }
        }.background(DEVStyle.canvas)
            .navigationTitle(file.lastPathComponent).navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(changed)
            .toolbar {
                if changed { ToolbarItem(placement: .topBarLeading) { Button("Zurück") { discard = true } } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showFind = true } label: { Image(systemName: "magnifyingglass") }.disabled(!loaded || !canEdit)
                    Button { diff = true } label: { Image(systemName: "rectangle.split.2x1") }.disabled(!changed)
                    Button("Sichern") { save() }.disabled(!changed || !canEdit)
                }
            }
            .confirmationDialog("Ungespeicherte Änderungen", isPresented: $discard, titleVisibility: .visible) {
                Button("Änderungen verwerfen", role: .destructive) { dismiss() }
            }
            .sheet(isPresented: $diff) {
                NavigationStack {
                    let result = DiffEngine.diff(old: original, new: content)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(result.lines.prefix(1000).enumerated()), id: \.offset) { _, line in
                                switch line {
                                case .same(let s): diffLine("  " + s, color: .secondary, background: .clear)
                                case .added(let s): diffLine("+ " + s, color: .green, background: .green.opacity(0.10))
                                case .removed(let s): diffLine("- " + s, color: .red, background: .red.opacity(0.10))
                                }
                            }
                        }.padding()
                    }.navigationTitle("+\(result.added) / −\(result.removed)")
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fertig") { diff = false } } }
                }
            }
            .alert("Datei", isPresented: Binding(get: { loaded && !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") { error = "" } } message: { Text(error) }
            .task { if !loaded { load() } }
    }
    private func diffLine(_ s: String, color: Color, background: Color) -> some View {
        Text(s).font(.caption.monospaced()).foregroundStyle(color).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(4).background(background)
    }
    private func readFile() throws -> String {
        guard DEVTranscript.inside(root, root: TerminalSession.projects), DEVTranscript.inside(file, root: root) else { throw CocoaError(.fileReadNoPermission) }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? Int.max) <= 1_000_000 else { throw CocoaError(.fileReadUnknown) }
        return try String(contentsOf: file, encoding: .utf8)
    }
    private func load() {
        do { let s = try readFile(); original = s; content = s; loaded = true }
        catch { self.error = "Nur UTF-8-Textdateien bis 1 MB. \(error.localizedDescription)" }
    }
    private func save() {
        guard canEdit else { return }
        do {
            // Refuse to overwrite edits belonging to another process.
            guard try readFile() == original else { error = "Datei wurde außerhalb des Editors geändert. Deine Änderungen wurden nicht überschrieben; kopiere deinen Text vor dem erneuten Öffnen."; return }
            try content.write(to: file, atomically: true, encoding: .utf8)
            original = content
        } catch { self.error = error.localizedDescription }
    }
}


@MainActor
private struct DEVImportView: View {
    @ObservedObject private var build = DEVBuildStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var repo = ""
    @State private var ref = ""
    @State private var name = ""
    @State private var error = ""
    @State private var selected = false
    private var targetName: String { name.isEmpty ? String(repo.split(separator: "/").last ?? "") : name }
    private var ready: Bool {
        JITBootstrap.ready && !TerminalSession.shared.started && !build.busy &&
        FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent("Toolchain/bin/sh").path)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Repository") {
                    TextField("owner/repository", text: $repo).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Branch, Tag oder SHA (optional)", text: $ref).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Zielordner (optional)", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Importieren") { start() }.disabled(!ready || repo.isEmpty)
                    Text("Lädt Quelldateien und Submodule. Kein Push auf GitHub. Private Repositories erfordern eine autorisierte Verbindung in Einrichtung.").font(.caption).foregroundStyle(.secondary)
                }.disabled(build.busy)
                if !ready && !build.busy {
                    Section {
                        Text("Import benötigt JIT, eine Toolchain und eine frische App-Instanz ohne laufenden Claude-Code-Prozess. Alternativ nutze github_download im Claude-Code-Terminal.")
                    }
                }
                if selected {
                    Section(build.status.rawValue) {
                        if build.busy { ProgressView() }
                        Text(build.output).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }.navigationTitle("GitHub-Import")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
                .alert("Import", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") { error = "" } } message: { Text(error) }
        }
    }
    private func start() {
        let r = repo.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = targetName
        guard r.range(of: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              n.range(of: "^[A-Za-z0-9_-][A-Za-z0-9._-]{0,79}$", options: .regularExpression) != nil,
              !["toolchain", "toolkit", "screenshots", "attachments"].contains(n.lowercased()) else {
            error = "Bitte owner/repository und einen gültigen neuen Ordner angeben."; return
        }
        guard !FileManager.default.fileExists(atPath: TerminalSession.projects.appendingPathComponent(n).path) else { error = "Zielordner existiert bereits."; return }
        selected = true
        build.importRepo(r, ref: ref.trimmingCharacters(in: .whitespacesAndNewlines), folder: n)
    }
}
