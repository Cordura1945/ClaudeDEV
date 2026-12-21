import SwiftUI
import UIKit
import PhotosUI

@MainActor
struct DEVChatView: View {
    let openDestination: (RootView.Tab) -> Void
    init(openDestination: @escaping (RootView.Tab) -> Void) { self.openDestination = openDestination }
    @State private var drawerOpen = false
    @State private var recent: [DEVRecentSession] = []
    @State private var historySearch = ""
    @State private var recentLoaded = false
    @State private var atBottom = true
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
    @StateObject private var bridge = DEVBridge()
    @State private var openAfterPanel = false
    @State private var checkedDraft: String?
    @State private var checkedAttachments: [String] = []
    @State private var newChatRequested = false
    @State private var promptScroll = 0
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
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    header
                    if entries.isEmpty {
                        ScrollView {
                            welcome.frame(minHeight: max(180, geometry.size.height * 0.43))
                                .frame(maxWidth: .infinity)
                        }
                        .scrollDismissesKeyboard(.interactively)
                    } else {
                        messageList
                    }
                    composer
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(drawerOpen)
                if drawerOpen {
                    Color.black.opacity(0.32).ignoresSafeArea()
                        .onTapGesture { closeDrawer() }
                        .accessibilityLabel("Menü schließen")
                        .accessibilityAddTraits(.isButton)
                    drawer
                        .frame(width: min(335, geometry.size.width * 0.87))
                        .background(DEVStyle.sidebar.ignoresSafeArea())
                        .transition(.move(edge: .leading))
                }
            }
            .background(DEVStyle.canvas.ignoresSafeArea())
            .foregroundStyle(DEVStyle.ink)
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
                    if resume { resumeChat(url) }
                    else { selectedHistory = url; entries = []; transcriptFingerprint = ""; refresh() }
                }
            }
            .sheet(isPresented: Binding(get: { bridge.panel }, set: { if !$0 { bridge.dismissPanel() } }), onDismiss: {
                bridge.dismissPanel()
                if openAfterPanel { openAfterPanel = false; openTerminal() }
            }) {
                DEVDialog(title: bridge.panelTitle) { openAfterPanel = true; bridge.dismissPanel() }
            }
            .fullScreenCover(isPresented: $showTerminal, onDismiss: {
                transcriptFingerprint = ""; refresh(); bridge.tick()
            }) {
                if let app = claude { MacTerminalView(app: app, arguments: arguments) }
            }
            .confirmationDialog("Neuen Chat beginnen?", isPresented: $newChatRequested, titleVisibility: .visible) {
                Button("Neuer Chat") { perform(.newChat) }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text("Der bisherige Chat bleibt im Verlauf.") }
            .alert("Sitzung", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) { Button("OK") { error = "" } } message: { Text(error) }
            .onAppear { apps.reload(); refresh() }
            .onChange(of: runtime.transcript) { _ in if selectedHistory == nil { refresh() } }
            .onReceive(NotificationCenter.default.publisher(for: .devOpenSession)) { _ in
                closeDrawer(); activeSession()
                if runtime.phase == .waiting { bridge.showPanel() }
            }
            .onChange(of: focused) { _, active in
                if active && arguments.isEmpty && !terminal.started && canStart { startChat() }
            }
            .onChange(of: bridge.delivered) { _, _ in
                if checkedDraft == draft && checkedAttachments == attachments { draft = ""; attachments = [] }
                checkedDraft = nil; checkedAttachments = []
                atBottom = true; promptScroll += 1
                refresh()
            }
            .onChange(of: bridge.switched) { _, _ in activeSession(); atBottom = true; promptScroll += 1 }
            .onChange(of: scene) { _, value in if value != .active { bridge.leave() } }
            .task(id: scene) { await monitor() }
        }
        .tint(DEVStyle.accent)
    }
    private func monitor() async {
        guard scene == .active else { return }
        apps.reload()
        var lastRefresh = Date.distantPast
        while !Task.isCancelled {
            if terminal.started && !showTerminal { bridge.tick() }
            if Date().timeIntervalSince(lastRefresh) > 0.85 {
                refresh()
                lastRefresh = Date()
            }
            do { try await Task.sleep(nanoseconds: bridge.sending ? 90_000_000 : 380_000_000) } catch { break }
        }
    }
    private var status: String {
        if selectedHistory != nil { return "Nur lesen" }
        if runtime.processExited { return "Sitzung beendet" }
        if bridge.sending { return "Übertragung" }
        if bridge.needsAction || bridge.inReview { return "Eingabe nötig" }
        if runtime.phase == .working { return "Claude Code arbeitet …" }
        return bridge.ready ? "Claude Code · bereit" : "Claude Code · lokal"
    }
    private var header: some View {
        HStack(spacing: 12) {
            Button {
                focused = false
                withAnimation(.easeOut(duration: 0.23)) { drawerOpen = true }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Menü öffnen")
            Spacer(minLength: 0)
            VStack(spacing: 3) {
                Text(selectedHistory == nil ? "ClaudeDEV" : "Gespeicherte Sitzung")
                    .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(selectedHistory != nil ? DEVStyle.muted : runtime.phase == .working || runtime.phase == .waiting ? DEVStyle.amber : bridge.ready ? DEVStyle.accent : DEVStyle.muted)
                        .frame(width: 6, height: 6)
                    Text(status)
                        .font(.caption).lineLimit(1)
                }.foregroundStyle(DEVStyle.muted)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Neuer Chat", systemImage: "square.and.pencil") { newChatRequested = true }
                    .disabled(!canStart || !bridge.canSubmit)
                Button("Modell auswählen", systemImage: "slider.horizontal.3") { perform(.model) }
                    .disabled(!canStart || !bridge.canSubmit)
                Button("Terminal öffnen", systemImage: "terminal") { openTerminal() }.disabled(!canStart || bridge.sending)
                Button("Claude Code importieren", systemImage: "square.and.arrow.down") { showApps = true }
                Button("Einrichtung", systemImage: "gearshape") { showHelp = true }
                if selectedHistory != nil {
                    Button("Zur aktiven Sitzung", systemImage: "bubble.left") { activeSession() }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 23, weight: .medium))
                    .frame(width: 44, height: 44)
            }.accessibilityLabel("Sitzungsoptionen")
        }.buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(DEVStyle.canvas)
    }

    private func closeDrawer() {
        withAnimation(.easeOut(duration: 0.23)) { drawerOpen = false }
    }
    private func activeSession() {
        if selectedHistory != nil { entries = [] }
        selectedHistory = nil
        transcriptFingerprint = ""
        refresh()
    }

    private func drawerLink(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            closeDrawer()
            action()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: symbol).frame(width: 24).foregroundStyle(DEVStyle.muted)
                Text(title).font(.body)
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 12)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var drawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ClaudeDEV").font(.system(size: 29, weight: .semibold, design: .serif))
                Spacer()
                Button { closeDrawer() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .medium))
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Menü schließen")
            }.padding(.horizontal, 20).padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    drawerLink("Neuer Chat", "square.and.pencil") { newChatRequested = true }
                        .disabled(!canStart || !bridge.canSubmit)
                    drawerLink("Aktive Sitzung", "bubble.left") { activeSession() }
                        .background(selectedHistory == nil ? DEVStyle.bubble : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    drawerLink("Projekte", "folder") { openDestination(.dev) }
                    drawerLink("Terminal", "terminal") { openTerminal() }.disabled(!canStart || bridge.sending)
                    Divider().padding(.vertical, 12)
                    Text("Verlauf").font(.caption.weight(.semibold)).foregroundStyle(DEVStyle.muted)
                        .padding(.horizontal, 12).padding(.bottom, 5)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(DEVStyle.muted)
                        TextField("Sitzungen suchen", text: $historySearch)
                            .font(.subheadline)
                    }.padding(11).background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    if !recentLoaded {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else if recent.isEmpty {
                        Text("Noch keine gespeicherten Sitzungen.").font(.footnote).foregroundStyle(DEVStyle.muted).padding(10)
                    }
                    ForEach(recent.filter { historySearch.isEmpty || $0.title.localizedCaseInsensitiveContains(historySearch) || $0.project.localizedCaseInsensitiveContains(historySearch) }) { session in
                        Button {
                            selectedHistory = session.url
                            entries = []
                            transcriptFingerprint = ""
                            refresh()
                            closeDrawer()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title).font(.subheadline).lineLimit(2)
                                Text(session.project + " · " + session.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2).foregroundStyle(DEVStyle.muted).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .background(selectedHistory == session.url ? DEVStyle.bubble : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                    drawerLink("Gesamter Verlauf", "clock.arrow.circlepath") { history = true }
                    Divider().padding(.vertical, 12)
                    Text("Werkzeuge").font(.caption.weight(.semibold)).foregroundStyle(DEVStyle.muted).padding(.horizontal, 12)
                    drawerLink("API-Chat", "network") { openDestination(.chat) }
                    drawerLink("Virtuelle Macs", "macwindow") { openDestination(.macs) }
                    drawerLink("Installieren", "arrow.down.circle") { openDestination(.install) }
                }.padding(.horizontal, 16)
            }.scrollDismissesKeyboard(.interactively)
            Divider()
            drawerLink("Einrichtung", "gearshape") { openDestination(.settings) }
                .padding(.horizontal, 16).padding(.vertical, 6)
        }.frame(maxHeight: .infinity)
            .task {
                recentLoaded = false
                let root = DEVSession.transcriptRoot
                recent = await Task.detached { DEVRecentSession.load(root: root, limit: 30) }.value
                recentLoaded = true
            }
    }

    private var messageList: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(DEVMessageGroup.groups(entries)) { group in
                            if group.activity { DEVActivity(entries: group.entries) }
                            else { DEVMessage(entry: group.entries[0]) }
                        }
                        if runtime.phase == .working && selectedHistory == nil {
                            HStack(spacing: 9) {
                                ProgressView().controlSize(.small)
                                Text("Claude Code arbeitet …").font(.footnote)
                            }.foregroundStyle(DEVStyle.muted)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                            .background(GeometryReader { anchor in
                                Color.clear.preference(key: DEVBottomKey.self, value: anchor.frame(in: .named("devChatScroll")).minY)
                            })
                    }.padding(.horizontal, 19).padding(.vertical, 16)
                }
                .coordinateSpace(name: "devChatScroll")
                .scrollDismissesKeyboard(.interactively)
                .onPreferenceChange(DEVBottomKey.self) { y in
                    atBottom = y < viewport.size.height + 160
                }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: entries.last?.id) { _ in
                    if atBottom { withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
                .onChange(of: promptScroll) { _, _ in
                    withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: selectedHistory) { _ in
                    atBottom = true
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .overlay(alignment: .bottom) {
                    if !atBottom {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                        } label: {
                            Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold))
                                .frame(width: 36, height: 36)
                                .background(DEVStyle.surface, in: Circle())
                                .overlay(Circle().strokeBorder(DEVStyle.line))
                        }.buttonStyle(.plain).accessibilityLabel("Zum Chatende").padding(.bottom, 6)
                    }
                }
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 17) {
            Image(systemName: "chevron.left.slash.chevron.right")
                .font(.system(size: 37, weight: .light)).foregroundStyle(DEVStyle.accent)
                .padding(.bottom, 3)
            Text(selectedHistory == nil ? "Was möchtest du entwickeln?" : "Keine lesbaren Nachrichten")
                .font(.system(size: 32, weight: .regular, design: .serif))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if selectedHistory != nil {
                Button("Zur aktiven Sitzung") { activeSession() }
            } else if !JITBootstrap.ready {
                Button { jit.enable() } label: { Label("JIT aktivieren", systemImage: "bolt") }
                    .buttonStyle(.bordered)
            } else if claude == nil {
                Button { showApps = true } label: { Label("Claude Code hinzufügen", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.bordered)
            } else if !terminal.started {
                Button { startChat() } label: { Label("Claude Code starten", systemImage: "play.fill") }
                    .buttonStyle(.bordered).disabled(!canStart)
            }
            if !terminal.status.isEmpty && selectedHistory == nil {
                Text(terminal.status).font(.footnote).foregroundStyle(DEVStyle.muted).textSelection(.enabled)
            }
        }.padding(25)
    }

    private var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var allowed: Bool {
        hasDraft && !importing && canStart && bridge.canSubmit
    }
    @ViewBuilder private var assistance: some View {
        if runtime.processExited {
            Text("Sitzung beendet. Schließe ClaudeDEV vollständig und öffne die App erneut.")
                .font(.footnote).foregroundStyle(DEVStyle.amber)
        } else if bridge.inReview {
            VStack(alignment: .leading, spacing: 8) {
                Text(bridge.notice).font(.footnote)
                HStack {
                    Button("Sitzung prüfen") { focused = false; bridge.showPanel() }
                    Spacer()
                    Button("Geprüft") { bridge.review() }.disabled(bridge.needsAction)
                }.font(.footnote.weight(.semibold))
            }.padding(12).background(DEVStyle.sidebar, in: RoundedRectangle(cornerRadius: 14))
        } else if !bridge.progress.isEmpty {
            HStack {
                ProgressView().controlSize(.small)
                Text(bridge.progress).font(.footnote)
                Spacer()
                if bridge.sending { Button("Abbrechen") { bridge.cancel() }.font(.footnote) }
            }.foregroundStyle(DEVStyle.muted)
        } else if bridge.needsAction || runtime.phase == .waiting {
            Button { focused = false; bridge.showPanel() } label: {
                HStack {
                    Label(runtime.phase == .waiting ? "Anfrage prüfen" : "Eingabe oder Menü prüfen", systemImage: "exclamationmark.bubble")
                    Spacer(); Image(systemName: "chevron.right")
                }.font(.subheadline.weight(.medium)).foregroundStyle(DEVStyle.amber).padding(10)
            }.buttonStyle(.plain)
        } else if !JITBootstrap.ready && !entries.isEmpty {
            Button("JIT aktivieren") { jit.enable() }
        }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let selectedHistory {
                HStack {
                    Button("Zur aktiven Sitzung") { activeSession() }
                    Spacer()
                    Button("Fortsetzen") { resumeChat(selectedHistory) }.buttonStyle(.borderedProminent)
                        .disabled(!canStart || !bridge.canSubmit)
                }.font(.subheadline).padding(10)
            } else {
                assistance
                VStack(alignment: .leading, spacing: 9) {
                    if importing { HStack { ProgressView(); Text("Kopiere Anhänge …").font(.caption) } }
                    if !attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(attachments, id: \.self) { path in
                                    HStack {
                                        Image(systemName: "doc")
                                        Text(URL(fileURLWithPath: path).lastPathComponent).lineLimit(1)
                                        Button { attachments.removeAll { $0 == path } } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Anhang entfernen")
                                    }.font(.caption).padding(8).background(DEVStyle.bubble, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    TextField("Beschreibe deine Aufgabe …", text: $draft, axis: .vertical)
                        .font(.body).lineLimit(1...7).focused($focused)
                        .accessibilityLabel("Prompt")
                        .disabled(bridge.sending)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding(.horizontal, 5).padding(.top, 5)
                    HStack(spacing: 3) {
                        Button { showFiles = true } label: {
                            Image(systemName: "paperclip").frame(width: 38, height: 38)
                        }.disabled(importing).accessibilityLabel("Dateien anhängen")
                        PhotosPicker(selection: $photos, maxSelectionCount: 6, matching: .images) {
                            Image(systemName: "photo").frame(width: 38, height: 38)
                        }.disabled(importing).accessibilityLabel("Fotos anhängen")
                        Button { perform(.model) } label: {
                            Label("Modell", systemImage: "slider.horizontal.3").font(.subheadline)
                                .frame(minHeight: 38)
                        }.disabled(!canStart || !bridge.canSubmit).accessibilityLabel("Modell auswählen")
                        Spacer(minLength: 0)
                        Button { send() } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 39, height: 39)
                                .background(DEVStyle.accent.opacity(allowed ? 1 : 0.35), in: Circle())
                        }.disabled(!allowed).accessibilityLabel("Nachricht senden")
                    }.font(.system(size: 17)).buttonStyle(.plain).foregroundStyle(DEVStyle.muted)
                }.padding(11)
                    .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 23))
                    .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(DEVStyle.line, lineWidth: 1))
            }
        }.padding(.horizontal, 15).padding(.top, 7).padding(.bottom, 7)
            .background(DEVStyle.canvas)
    }
    private func startChat() {
        guard !terminal.started, let app = claude, canStart else { return }
        bridge.start(app, arguments: arguments)
    }
    private func openTerminal() {
        guard !bridge.sending else { return }
        guard canStart else {
            error = "Claude Code und aktives JIT sind erforderlich. Wenn bereits ein anderes Programm läuft, starte ClaudeDEV neu."
            return
        }
        focused = false
        startChat()
        showTerminal = true
    }
    private func resumeChat(_ url: URL) {
        guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
              DEVTranscript.inside(url, root: DEVSession.transcriptRoot) else { return }
        if terminal.started && runtime.sessionID?.lowercased() == id.uuidString.lowercased() { activeSession(); return }
        perform(.resume(id.uuidString.lowercased()))
    }
    private func perform(_ action: DEVBridge.Request) {
        guard canStart, bridge.canSubmit else { error = "Bitte prüfe die aktive Sitzung und den JIT-Status."; return }
        focused = false
        if !terminal.started, case .resume(let id) = action, let app = claude, arguments.isEmpty {
            activeSession()
            bridge.start(app, arguments: "--resume " + id)
            return
        }
        if !terminal.started, case .newChat = action, arguments.isEmpty {
            activeSession(); startChat(); return
        }
        activeSession()
        startChat()
        bridge.begin(action, entries: entries)
    }
    private func send() {
        guard allowed, selectedHistory == nil else { return }
        var text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/") || text.hasPrefix("!") {
            error = "Für Befehle nutze das Menü oben rechts oder das Terminal. Dein Entwurf bleibt hier."
            return
        }
        if !attachments.isEmpty {
            text += "\n\nAnhänge (lokale Dateipfade, bei Bedarf lesen):\n" + attachments.joined(separator: "\n")
        }
        guard !text.isEmpty, text.utf8.count <= 100_000 else { error = "Leerer oder zu langer Prompt."; return }
        guard !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && !["\n","\r","\t"].contains(String($0)) }) else { error = "Der Prompt enthält Steuerzeichen."; return }
        checkedDraft = draft
        checkedAttachments = attachments
        atBottom = true
        promptScroll += 1
        perform(.message(text))
    }
    private func refresh() {
        guard let file = selectedHistory ?? runtime.transcript else { if !entries.isEmpty { entries = [] }; return }
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let fingerprint = "\(file.path)|\(values?.fileSize ?? -1)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        guard fingerprint != transcriptFingerprint else { return }
        if let result = try? DEVTranscript.read(file, root: DEVSession.transcriptRoot) {
            transcriptFingerprint = fingerprint
            if selectedHistory == nil { runtime.observeTranscript(result) }
            if result != entries { entries = result }
        }
    }
}

private struct DEVBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct DEVMessageGroup: Identifiable {
    var entries: [DEVEntry]
    var id: String { entries[0].id }
    var activity: Bool { entries[0].kind == .tool || entries[0].kind == .result }
    static func groups(_ entries: [DEVEntry]) -> [Self] {
        var groups: [Self] = []
        for entry in entries {
            if (entry.kind == .tool || entry.kind == .result), groups.last?.activity == true {
                groups[groups.count - 1].entries.append(entry)
            } else { groups.append(Self(entries: [entry])) }
        }
        return groups
    }
}

private struct DEVActivity: View {
    let entries: [DEVEntry]
    @State private var expanded = false
    private var tools: [DEVEntry] { entries.filter { $0.kind == .tool } }
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(entries) { entry in
                    Label(entry.text, systemImage: entry.kind == .tool ? "terminal" : "arrow.turn.down.right")
                        .font(.caption).foregroundStyle(DEVStyle.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.top, 9)
        } label: {
            HStack {
                Image(systemName: "terminal").font(.caption)
                Text(tools.isEmpty ? "Werkzeugantwort" : tools.count == 1 ? tools[0].text : "\(tools.count) Werkzeugaufrufe")
                    .font(.footnote.weight(.medium))
            }.foregroundStyle(DEVStyle.muted)
        }.tint(DEVStyle.muted).padding(12)
            .background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 11))
    }
}

private struct DEVMessage: View {
    let entry: DEVEntry
    var body: some View {
        switch entry.kind {
        case .user:
            HStack(alignment: .top) {
                Spacer(minLength: 45)
                Text(entry.text).font(.body).textSelection(.enabled)
                    .padding(.horizontal, 15).padding(.vertical, 12)
                    .background(DEVStyle.bubble, in: RoundedRectangle(cornerRadius: 18))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 11) {
                DEVFormattedMessage(text: entry.text)
                Button { UIPasteboard.general.string = entry.text } label: {
                    Image(systemName: "doc.on.doc").font(.system(size: 14))
                        .foregroundStyle(DEVStyle.muted).frame(width: 36, height: 32, alignment: .leading)
                }.buttonStyle(.plain).accessibilityLabel("Antwort kopieren")
            }.frame(maxWidth: .infinity, alignment: .leading)
        case .tool, .result:
            EmptyView()
        }
    }
}

private struct DEVRecentSession: Identifiable, Sendable {
    let url: URL
    let date: Date
    let title: String
    var id: URL { url }
    var project: String { url.deletingLastPathComponent().lastPathComponent }
    static func load(root: URL, limit: Int) -> [Self] {
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
        var found: [(URL, Date)] = []
        var visited = 0
        while let url = e?.nextObject() as? URL, visited < 3000 {
            visited += 1
            guard url.pathExtension == "jsonl", UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  DEVTranscript.inside(url, root: root),
                  let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]), v.isRegularFile == true else { continue }
            found.append((url, v.contentModificationDate ?? .distantPast))
        }
        return found.sorted { $0.1 > $1.1 }.prefix(limit).map { url, date in
            let first = (try? DEVTranscript.read(url, root: root))?.first { $0.kind == .user }?.text
            let title = first.map { String($0.prefix(100)).replacingOccurrences(of: "\n", with: " ") } ?? "Gespeicherte Sitzung"
            return Self(url: url, date: date, title: title)
        }
    }
}

@MainActor
private struct DEVHistoryView: View {
    let select: (URL, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [DEVRecentSession] = []
    @State private var query = ""
    @ObservedObject private var terminal = TerminalSession.shared
    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.project.localizedCaseInsensitiveContains(query) }) { session in
                    VStack(alignment: .leading, spacing: 9) {
                        Button { select(session.url, false) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title).font(.subheadline.weight(.medium)).foregroundStyle(DEVStyle.ink).lineLimit(2)
                                Text(session.project + " · " + session.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(DEVStyle.muted).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Button("Fortsetzen") { select(session.url, true) }.font(.caption).buttonStyle(.borderless)
                    }.listRowBackground(DEVStyle.surface)
                }
                if sessions.isEmpty { ContentUnavailableView("Keine gespeicherten Sitzungen", systemImage: "clock") }
                Text("Bis zu 100 lokale Sitzungen. Tippe auf einen Titel zum Lesen oder auf Fortsetzen zum Weiterarbeiten.").font(.caption).foregroundStyle(DEVStyle.muted)
                    .listRowBackground(Color.clear)
            }.searchable(text: $query, prompt: "Sitzungen suchen")
                .scrollContentBackground(.hidden).background(DEVStyle.canvas)
                .navigationTitle("Verlauf")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
                .task {
                    let root = DEVSession.transcriptRoot
                    sessions = await Task.detached { DEVRecentSession.load(root: root, limit: 100) }.value
                }
        }
        .tint(DEVStyle.accent)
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
                    }.background(DEVStyle.code, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DEVStyle.line, lineWidth: 1))
                } else {
                    Text((try? AttributedString(markdown: block.value, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(block.value))
                        .font(.body).lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
