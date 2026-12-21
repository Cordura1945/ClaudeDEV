import SwiftUI
import UIKit
import PhotosUI

@MainActor
struct DEVChatView: View {
    @ObservedObject private var runtime = DEVSession.shared
    @ObservedObject private var build = DEVBuildStore.shared
    @ObservedObject private var terminal = TerminalSession.shared
    @ObservedObject private var apps = MacAppsStore.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @Environment(\.scenePhase) private var scene
    @AppStorage("terminal.arguments") private var arguments = ""
    @State private var draft = ""
    @State private var entries: [DEVEntry] = []
    @State private var showTerminal = false
    @State private var showApps = false
    @State private var showHelp = false
    @State private var history = false
    @State private var pendingResume: String?
    @State private var showFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var attachments: [String] = []
    @State private var importing = false
    @State private var error = ""
    @State private var transcriptFingerprint = ""
    @State private var selectedHistory: URL?
    @FocusState private var focused: Bool
    private var claude: MacApp? {
        apps.apps.first { $0.canRun && URL(fileURLWithPath: $0.executable).lastPathComponent.lowercased().hasPrefix("claude") }
    }
    private var canStart: Bool { !build.busy && claude != nil && JITBootstrap.ready && (terminal.started || henge_tl_ran_program() == 0) }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 15) {
                            if entries.isEmpty { welcome }
                            ForEach(entries) { entry in DEVMessage(entry: entry) }
                            if runtime.phase == .working && selectedHistory == nil {
                                HStack { ProgressView(); Text("Claude Code arbeitet").font(.footnote).foregroundStyle(.secondary) }.padding()
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }.padding(16)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: entries.last?.id) { _ in
                        withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                composer
            }
            .background(DEVStyle.canvas)
            .navigationTitle("ClaudeDEV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { history = true } label: { Image(systemName: "clock.arrow.circlepath") }.accessibilityLabel("Sitzungsverlauf")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Terminal öffnen", systemImage: "terminal") { openTerminal() }.disabled(!canStart)
                        Button("Claude Code importieren", systemImage: "square.and.arrow.down") { showApps = true }
                        Button("Einrichtung", systemImage: "gearshape") { showHelp = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showFiles) {
                DEVAttachmentPicker(pick: { urls in
                    showFiles = false
                    importing = true
                    Task {
                        let result = await Task.detached { DEVAttachments.copy(urls) }.value
                        attachments.append(contentsOf: result.paths)
                        importing = false
                        if result.failed > 0 { error = "\(result.failed) Dateien konnten nicht importiert werden (maximal 50 MB pro Datei)." }
                    }
                }, cancel: { showFiles = false })
            }
            .onChange(of: photos) { _, items in
                guard !items.isEmpty else { return }
                photos = []
                importing = true
                Task {
                    let result = await Screenshots.save(items)
                    attachments.append(contentsOf: result.paths)
                    importing = false
                    if result.failed > 0 { error = "\(result.failed) Bilder konnten nicht importiert werden." }
                }
            }
            .sheet(isPresented: $showApps, onDismiss: { apps.reload() }) { MacAppsView() }
            .sheet(isPresented: $showHelp) { NavigationStack { DEVSetupView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { showHelp = false } } } } }
            .sheet(isPresented: $history) {
                DEVHistoryView { url, resume in
                    history = false
                    if resume, let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !terminal.started {
                        pendingResume = id.uuidString.lowercased()
                        selectedHistory = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openTerminal() }
                    } else { selectedHistory = url; transcriptFingerprint = ""; refresh() }
                }
            }
            .fullScreenCover(isPresented: $showTerminal, onDismiss: {
                transcriptFingerprint = ""; refresh()
            }) {
                if let app = claude {
                    MacTerminalView(app: app, arguments: pendingResume.map { "--resume \($0)" } ?? arguments)
                }
            }
            .alert("Sitzung", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") { error = "" } } message: { Text(error) }
            .onAppear { apps.reload(); refresh() }
            .onChange(of: runtime.transcript) { _ in if selectedHistory == nil { refresh() } }
            .onReceive(NotificationCenter.default.publisher(for: .devOpenSession)) { _ in openTerminal() }
            .task(id: scene) {
                guard scene == .active else { return }
                apps.reload()
                while !Task.isCancelled {
                    refresh()
                    do { try await Task.sleep(nanoseconds: 1_300_000_000) } catch { break }
                }
            }
        }
        .tint(DEVStyle.accent)
    }
    private var statusBar: some View {
        HStack(spacing: 10) {
            Circle().fill(runtime.phase == .working || runtime.phase == .waiting ? DEVStyle.amber : runtime.maySend ? DEVStyle.accent : .secondary).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedHistory == nil ? runtime.phase.rawValue : "Archiv · nur lesen").font(.subheadline.weight(.semibold))
                Text(runtime.eventsConnected ? "Lokale Claude-Code-Sitzung" : "Terminal-Verbindung erforderlich").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if selectedHistory != nil {
                Button("Zur Sitzung") { selectedHistory = nil; transcriptFingerprint = ""; refresh() }.font(.caption.weight(.semibold))
            } else {
                Button { openTerminal() } label: { Image(systemName: "terminal").font(.title3).padding(8) }
                    .disabled(!canStart).accessibilityLabel("Echtes Terminal öffnen")
            }
        }.padding(.horizontal, 18).padding(.vertical, 11)
            .background(DEVStyle.surface)
            .overlay(alignment: .bottom) { Rectangle().fill(DEVStyle.line).frame(height: 1) }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(DEVStyle.accent.opacity(0.13)).frame(width: 56, height: 56)
                Image(systemName: "chevron.left.slash.chevron.right").font(.system(size: 24, weight: .semibold)).foregroundStyle(DEVStyle.accent)
            }
            Text("Deine mobile\nEntwicklungsumgebung").font(.largeTitle.weight(.semibold))
            Text("Schreibe Code, öffne Projekte und erstelle Apps mit Claude Code direkt auf deinem iPhone.").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                readyRow("JIT", ok: JITBootstrap.ready)
                Divider()
                readyRow("Claude Code", ok: claude != nil)
                Divider()
                readyRow("Sitzungsereignisse", ok: runtime.eventsConnected)
            }.devCard()
            if !JITBootstrap.ready {
                Button { jit.enable() } label: { Label("JIT aktivieren", systemImage: "bolt.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            } else if claude == nil {
                Button { showApps = true } label: { Label("Claude Code hinzufügen", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            } else {
                Button { openTerminal() } label: { Label(terminal.started ? "Sitzung öffnen" : "Claude Code starten", systemImage: "terminal").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).disabled(!canStart)
            }
            if !terminal.status.isEmpty { Text(terminal.status).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled) }
            if runtime.phase == .interrupted { Text("Die letzte Sitzung wurde gespeichert. Nutze den Verlauf, um sie zu lesen oder fortzusetzen.").font(.footnote).foregroundStyle(.secondary) }
        }.padding(.top, 14)
    }
    private func readyRow(_ label: String, ok: Bool) -> some View {
        HStack { Image(systemName: ok ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(ok ? DEVStyle.accent : .secondary); Text(label); Spacer(); Text(ok ? "Bereit" : "Offen").font(.caption).foregroundStyle(.secondary) }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if runtime.eventsConnected && !runtime.confirmed && [.ready, .finished].contains(runtime.phase) && selectedHistory == nil {
                Button("Terminal ist bereit – Chat freigeben") { runtime.confirmReady() }.font(.footnote.weight(.semibold))
                Text("Erst bestätigen, wenn Claude Code eingeloggt ist und auf deinen Prompt wartet.").font(.caption).foregroundStyle(.secondary)
            }
            if runtime.phase == .waiting { Label("Bitte im Terminal antworten.", systemImage: "exclamationmark.bubble").font(.footnote).foregroundStyle(DEVStyle.amber) }
            if importing { HStack { ProgressView(); Text("Kopiere Anhänge …").font(.caption) } }
            if !attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(attachments, id: \.self) { path in
                            HStack {
                                Text(URL(fileURLWithPath: path).lastPathComponent).lineLimit(1)
                                Button { attachments.removeAll { $0 == path } } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Anhang entfernen")
                            }.font(.caption).padding(7).background(DEVStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Aufgabe beschreiben …", text: $draft, axis: .vertical)
                    .lineLimit(1...7).focused($focused)
                    .accessibilityLabel("Prompt")
                Button {
                    if runtime.maySend { send() } else { openTerminal() }
                } label: {
                    Image(systemName: runtime.maySend ? "arrow.up" : "terminal")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(DEVStyle.canvas)
                        .frame(width: 42, height: 42).background(DEVStyle.accent, in: RoundedRectangle(cornerRadius: 13))
                }.disabled(importing || selectedHistory != nil || (runtime.maySend ? draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !canStart))
                    .accessibilityLabel(runtime.maySend ? "Prompt senden" : "Terminal öffnen")
            }
            HStack {
                Button { showFiles = true } label: { Image(systemName: "paperclip") }.disabled(importing || selectedHistory != nil).accessibilityLabel("Dateien anhängen")
                PhotosPicker(selection: $photos, maxSelectionCount: 6, matching: .images) { Image(systemName: "photo") }.disabled(importing || selectedHistory != nil).accessibilityLabel("Fotos anhängen")
                Button { openTerminal() } label: { Image(systemName: "terminal") }.disabled(!canStart).accessibilityLabel("Befehle und Modellwahl")
                Spacer()
                Text("Claude Code · lokal").foregroundStyle(.secondary)
            }.font(.caption)
        }.padding(14).background(DEVStyle.surface)
            .overlay(alignment: .top) { Rectangle().fill(DEVStyle.line).frame(height: 1) }
    }
    private func openTerminal() {
        guard canStart else {
            error = "Claude Code und aktives JIT sind erforderlich. Wenn bereits ein anderes Programm läuft, starte ClaudeDEV neu."
            return
        }
        focused = false; runtime.terminalOpened(); showTerminal = true
    }
    private func send() {
        guard runtime.maySend, selectedHistory == nil else { return }
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !attachments.isEmpty {
            text += "\n\nAnhänge (lokale Dateipfade, bei Bedarf lesen):\n" + attachments.joined(separator: "\n")
        }
        guard !text.isEmpty, text.utf8.count <= 100_000 else { error = "Leerer oder zu langer Prompt."; return }
        guard !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && !["\n","\r","\t"].contains(String($0)) }) else { error = "Der Prompt enthält Steuerzeichen."; return }
        if text.contains("\n") || text.contains("\r") || text.contains("\t") {
            guard terminal.read({ $0.bracketedPaste }) else { error = "Mehrzeilige Eingabe in dieser Terminal-Sitzung bitte direkt im Terminal einfügen."; return }
        }
        // Never translate approvals into terminal keys. The full terminal is required for questions.
        terminal.paste(text)
        terminal.send("\r")
        runtime.didSend(); draft = ""; attachments = []; focused = false
    }
    private func refresh() {
        guard let file = selectedHistory ?? runtime.transcript else { if !entries.isEmpty { entries = [] }; return }
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let fingerprint = "\(file.path)|\(values?.fileSize ?? -1)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        guard fingerprint != transcriptFingerprint else { return }
        if let result = try? DEVTranscript.read(file, root: DEVSession.transcriptRoot) {
            transcriptFingerprint = fingerprint
            if result != entries { entries = result }
        }
    }
}

private struct DEVMessage: View {
    let entry: DEVEntry
    var body: some View {
        switch entry.kind {
        case .user:
            HStack(alignment: .top) {
                Spacer(minLength: 40)
                Text(entry.text).textSelection(.enabled).padding(14)
                    .background(DEVStyle.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 9) {
                Label("Claude Code", systemImage: "chevron.left.slash.chevron.right").font(.caption.weight(.semibold)).foregroundStyle(DEVStyle.accent)
                // Keep multiline code intact and allow copying.
                DEVFormattedMessage(text: entry.text)
            }.devCard()
        case .tool, .result:
            HStack {
                Image(systemName: entry.kind == .tool ? "wrench.and.screwdriver" : "arrow.turn.down.right")
                Text(entry.text).lineLimit(3)
                Spacer()
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
        }
    }
}

@MainActor
private struct DEVHistoryView: View {
    let select: (URL, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    var body: some View {
        NavigationStack {
            List {
                ForEach(files, id: \.self) { url in
                    VStack(alignment: .leading, spacing: 8) {
                        Button { select(url, false) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(url.deletingLastPathComponent().lastPathComponent).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(url.deletingPathExtension().lastPathComponent).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        if !TerminalSession.shared.started {
                            Button("Fortsetzen") { select(url, true) }.font(.caption)
                        }
                    }
                }
                if files.isEmpty { ContentUnavailableView("Keine gespeicherten Sitzungen", systemImage: "clock") }
                Text("Bis zu 100 lokale Sitzungen. Nach dem Start einer Sitzung verwende /resume im Terminal.").font(.caption).foregroundStyle(.secondary)
            }.navigationTitle("Verlauf")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
                .task {
                    let root = DEVSession.transcriptRoot
                    files = await Task.detached {
                        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
                        var found: [(URL, Date)] = []
                        while let url = e?.nextObject() as? URL, found.count < 1500 {
                            guard url.pathExtension == "jsonl", UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                                  DEVTranscript.inside(url, root: root),
                                  let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]), v.isRegularFile == true else { continue }
                            found.append((url, v.contentModificationDate ?? .distantPast))
                        }
                        return Array(found.sorted { $0.1 > $1.1 }.prefix(100).map { $0.0 })
                    }.value
                }
        }
    }
}


/// Fenced code blocks are kept separate from prose so copying never includes Markdown markup.
private struct DEVFormattedMessage: View {
    let text: String
    struct Block: Identifiable {
        let id: Int
        let code: Bool
        let language: String
        let value: String
    }
    private var blocks: [Block] {
        var result: [Block] = []
        var code = false, language = "", buffer: [String] = []
        func flush() {
            if !buffer.isEmpty {
                result.append(Block(id: result.count, code: code, language: language, value: buffer.joined(separator: "\n")))
                buffer.removeAll()
            }
        }
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```"), (!code || line.trimmingCharacters(in: .whitespaces) == "```") {
                flush()
                code.toggle()
                language = code ? String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces) : ""
            } else { buffer.append(line) }
        }
        flush()
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks) { block in
                if block.code {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(block.language.isEmpty ? "Code" : block.language).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Spacer()
                            Button { UIPasteboard.general.string = block.value } label: { Label("Kopieren", systemImage: "doc.on.doc").font(.caption) }
                        }.padding(9)
                        Divider()
                        ScrollView(.horizontal) {
                            Text(SyntaxHighlighter.highlight(block.value, language: block.language))
                                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                .padding(10)
                        }
                    }.background(DEVStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Text((try? AttributedString(markdown: block.value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(block.value))
                        .font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
