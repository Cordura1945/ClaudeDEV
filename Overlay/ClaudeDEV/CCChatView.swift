import SwiftUI
import UIKit
import PhotosUI

/// The main screen: a chat with the real Claude Code, in the style of the owner's Claudia app.
@MainActor
struct DEVChatView: View {
    let openDestination: (RootView.Tab) -> Void
    init(openDestination: @escaping (RootView.Tab) -> Void) { self.openDestination = openDestination }

    @ObservedObject private var engine = ClaudeEngine.shared
    @ObservedObject private var apps = MacAppsStore.shared
    @ObservedObject private var jit = JITCoordinator.shared
    @Environment(\.scenePhase) private var scene
    @AppStorage("claudedev.name") private var name = ""
    /// The unsent text survives closing the app, which starting anew often asks for.
    @AppStorage("claudedev.draft") private var savedDraft = ""

    @State private var drawerOpen = false
    @State private var draft = ""
    @State private var projects: [String] = []
    @State private var attachments: [ClaudeEngine.Attachment] = []
    @State private var importing = false
    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var showModels = false
    @State private var showSettings = false
    @State private var showLogin = false
    @State private var showTerminal = false
    @State private var showApps = false
    @State private var alert: String?
    @State private var askAllowAll = false
    @State private var atBottom = true
    @State private var scrollRequest = 0
    @FocusState private var focused: Bool

    private var reading: Bool { engine.viewing != nil }
    private var shown: [CCItem] { reading ? engine.viewingItems : engine.items }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                VStack(spacing: 0) {
                    header
                    if reading { readingBanner }
                    if shown.isEmpty && !reading { emptyState }
                    else if reading && shown.isEmpty { emptyReader }
                    else { messageList }
                    if reading { resumeBar } else { composer }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(drawerOpen)
                if drawerOpen {
                    Color.black.opacity(0.35).ignoresSafeArea()
                        .onTapGesture { closeDrawer() }
                        .accessibilityLabel("Menü schließen").accessibilityAddTraits(.isButton)
                        .transition(.opacity)
                    CCDrawer(close: closeDrawer, openDestination: openDestination, newChat: newChat,
                             openSettings: { showSettings = true }, openTerminal: openTerminal)
                        .frame(width: min(300, geo.size.width * 0.84))
                        .background(DEVStyle.sidebar.ignoresSafeArea())
                        .transition(.move(edge: .leading))
                        .gesture(DragGesture().onEnded { if $0.translation.width < -60 { closeDrawer() } })
                }
            }
            .background(DEVStyle.canvas.ignoresSafeArea())
            .foregroundStyle(DEVStyle.ink)
            .gesture(DragGesture().onEnded { v in
                if !drawerOpen, v.startLocation.x < 28, v.translation.width > 70 { openDrawer() }
            })
        }
        .tint(DEVStyle.accent)
        .sheet(isPresented: $showFiles) {
            DEVAttachmentPicker(pick: { urls in showFiles = false; importFiles(urls) }, cancel: { showFiles = false })
        }
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 6, matching: .images)
        .onChange(of: photos) { _, items in importPhotos(items) }
        .sheet(isPresented: $showModels) { CCModelSheet() }
        .sheet(isPresented: $showSettings) { NavigationStack { DEVSetupView(openLogin: { showSettings = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showLogin = true } }) } }
        .sheet(isPresented: $showLogin) { CCLoginSheet(openTerminal: { showLogin = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { openTerminal() } }) }
        .sheet(isPresented: $showApps, onDismiss: { apps.reload() }) { MacAppsView() }
        .fullScreenCover(isPresented: $showTerminal) {
            if let app = engine.claudeApp { MacTerminalView(app: app, arguments: UserDefaults.standard.string(forKey: "terminal.arguments") ?? "") }
        }
        .modifier(CCAllowAllConfirm(shown: $askAllowAll))
        .alert("ClaudeDEV", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK") { alert = nil }
        } message: { Text(alert ?? "") }
        .onAppear {
            apps.reload()
            if draft.isEmpty { draft = savedDraft }
            loadProjects()
        }
        .onChange(of: scene) { _, now in
            if now == .active { loadProjects() } else { savedDraft = draft }
        }
        .onReceive(NotificationCenter.default.publisher(for: .devOpenSession)) { _ in closeDrawer(); engine.closeViewer() }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 4) {
            Button { openDrawer() } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 20, weight: .medium)).frame(width: 44, height: 44)
            }.accessibilityLabel("Menü öffnen")
            Spacer(minLength: 0)
            Button { showModels = true } label: {
                VStack(spacing: 1) {
                    Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 3) {
                        if engine.state == .working { CCMark(size: 13, animating: true) }
                        Text(modelLabel).font(.system(size: 12)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    }.foregroundStyle(DEVStyle.muted)
                }.padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel("Modell: \(modelLabel). Ändern")
            Spacer(minLength: 0)
            Button { newChat() } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44)
            }.accessibilityLabel("Neuer Chat").disabled(engine.busy)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .background(DEVStyle.canvas)
    }
    private var title: String {
        if reading { return "Gespeicherter Chat" }
        if let first = engine.items.first(where: { if case .user = $0.body { return true }; return false }), case .user(let t, _, _) = first.body, !t.isEmpty {
            return String(t.prefix(40))
        }
        return "ClaudeDEV"
    }
    private var modelLabel: String {
        let active = engine.activeModel
        return active.isEmpty ? CCModels.pretty(engine.selectedModel) : CCModels.pretty(active)
    }

    // MARK: empty state

    private var emptyState: some View {
        GeometryReader { area in
        ScrollView {
            VStack(spacing: 10) {
                CCMark(size: focused ? 72 : 124)
                    .padding(.bottom, 10)
                    .animation(.easeOut(duration: 0.25), value: focused)
                Text(CCGreeting.text(name: name))
                    .font(.system(size: 34, weight: .regular, design: .serif))
                    .multilineTextAlignment(.center)
                Text("Wie kann ich dir heute helfen?")
                    .font(.system(size: 19, design: .serif)).foregroundStyle(DEVStyle.muted)
                    .multilineTextAlignment(.center)
                if let resume = engine.pendingResume, !engine.hasStarted {
                    Label("Die letzte Sitzung wird mit deiner nächsten Nachricht fortgesetzt.", systemImage: "arrow.uturn.forward")
                        .font(.footnote).foregroundStyle(DEVStyle.muted).padding(.top, 8)
                        .accessibilityHint(resume)
                }
                setupHint.padding(.top, 10)
                if !engine.hasStarted && projects.count > 1 && engine.pendingResume == nil { projectMenu.padding(.top, 12) }
            }
            .padding(.horizontal, 28).padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: area.size.height)
        }
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture { focused = false }
        }
    }

    /// Which folder Claude Code works in. Fixed once it runs, so it is asked for here.
    private var projectMenu: some View {
        Menu {
            Picker("Projekt", selection: Binding(get: { projects.contains(engine.projectFolder) ? engine.projectFolder : "" }, set: { engine.setProject($0) })) {
                Text("Alle Projekte").tag("")
                ForEach(projects, id: \.self) { Text($0).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 13))
                Text(projects.contains(engine.projectFolder) ? engine.projectFolder : "Alle Projekte").font(.system(size: 14, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(DEVStyle.muted).padding(.horizontal, 14).frame(minHeight: 36)
            .background(DEVStyle.surface, in: Capsule()).overlay(Capsule().strokeBorder(DEVStyle.line))
        }
        .accessibilityLabel("Projektordner wählen")
    }
    private func loadProjects() {
        guard !engine.hasStarted else { return }
        let root = TerminalSession.projects
        let found = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        projects = found.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && !DEVWorkspaceView.reserved.contains($0.lastPathComponent) }
            .map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var emptyReader: some View {
        VStack {
            Spacer()
            if engine.loadingViewer { CCMark(size: 40, animating: true) }
            else { Text("Dieser Chat enthält keine lesbaren Nachrichten.").font(.subheadline).foregroundStyle(DEVStyle.muted) }
            Spacer()
        }.frame(maxWidth: .infinity)
    }

    /// What is missing before the first message, with one button to fix it.
    @ViewBuilder private var setupHint: some View {
        if engine.claudeApp == nil {
            hintCard("Claude Code fehlt noch", "Importiere deine Claude-Code-Programmdatei (macOS arm64).", "Claude Code hinzufügen") { showApps = true }
        } else if !JITBootstrap.ready {
            hintCard("JIT ist aus", "Ohne JIT kann Claude Code auf dem iPhone nicht laufen.", "JIT aktivieren") { jit.enable() }
        } else if let b = engine.blocker, !engine.hasStarted {
            hintCard("Gerade nicht möglich", b, nil) {}
        }
    }
    private func hintCard(_ title: String, _ text: String, _ button: String?, action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(text).font(.subheadline).foregroundStyle(DEVStyle.muted).multilineTextAlignment(.center)
            if let button {
                Button(action: action) {
                    Text(button).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).frame(minHeight: 40).background(DEVStyle.accent, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(18).frame(maxWidth: 340)
        .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(DEVStyle.line))
    }

    // MARK: messages

    private struct Turn: Identifiable {
        let id: String
        var user: CCItem?
        var replies: [CCItem] = []
    }
    private var turns: [Turn] {
        var out: [Turn] = []
        for item in shown {
            if case .user = item.body { out.append(Turn(id: item.id, user: item)) }
            else if out.isEmpty { out.append(Turn(id: "start-" + item.id, replies: [item])) }
            else { out[out.count - 1].replies.append(item) }
        }
        // A plan and a question have a card of their own: the tool's card beside it says nothing more.
        for i in out.indices {
            let carded = Set(out[i].replies.compactMap { item -> String? in
                if case .permission(let p) = item.body, p.kind != .tool { return p.toolUseID } else { return nil }
            })
            if !carded.isEmpty { out[i].replies.removeAll { carded.contains($0.id) } }
            // Allowed without asking: the tool's card is enough.
            out[i].replies.removeAll { if case .permission(let p) = $0.body { return p.state == .allowedAuto } else { return false } }
        }
        return out
    }
    private var chatMarkdown: String {
        let first = shown.compactMap { item -> String? in if case .user(let t, _, _) = item.body, !t.isEmpty { return t } else { return nil } }.first
        return CCExport.markdown(shown, title: String((first ?? "Chat mit Claude Code").prefix(80)))
    }

    private var messageList: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        let all = turns
                        ForEach(Array(all.enumerated()), id: \.element.id) { n, turn in
                            turnView(turn, last: n == all.count - 1)
                        }
                        if engine.state == .working && !reading { workingRow }
                        Color.clear.frame(height: 1).id("bottom")
                            .background(GeometryReader { g in
                                Color.clear.preference(key: CCBottomKey.self, value: g.frame(in: .named("chat")).minY)
                            })
                    }
                    .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 18)
                }
                .coordinateSpace(name: "chat")
                .scrollDismissesKeyboard(.interactively)
                .modifier(CCStartAtEnd())
                .onPreferenceChange(CCBottomKey.self) { y in
                    let now = y < viewport.size.height + 80
                    if now != atBottom { atBottom = now }
                }
                .onChange(of: engine.items) { _, _ in
                    if atBottom && !reading { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: scrollRequest) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: engine.viewing) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: engine.viewingItems.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .overlay(alignment: .bottom) {
                    if !atBottom {
                        Button { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) } } label: {
                            Image(systemName: "arrow.down").font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .background(DEVStyle.surface, in: Circle())
                                .overlay(Circle().strokeBorder(DEVStyle.line))
                                .shadow(color: DEVStyle.shadow, radius: 8, y: 2)
                        }
                        .buttonStyle(.plain).padding(.bottom, 10)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .accessibilityLabel("Nach unten")
                    }
                }
                .animation(.easeOut(duration: 0.2), value: atBottom)
            }
        }
    }

    @ViewBuilder private func turnView(_ turn: Turn, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let u = turn.user, case .user(let text, let images, let files) = u.body {
                CCUserBubble(text: text, images: images, files: files)
            }
            let live = last && engine.state == .working && !reading
            ForEach(Array(turn.replies.enumerated()), id: \.element.id) { i, item in
                replyView(item, streaming: live && i == turn.replies.count - 1)
            }
            let answer = turn.replies.compactMap { item -> String? in if case .assistant(let t) = item.body { return t } else { return nil } }.joined(separator: "\n\n")
            if !answer.isEmpty && !live {
                HStack(spacing: 2) {
                    CopyButton(text: answer)
                    ShareLink(item: answer) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 14)).foregroundStyle(DEVStyle.muted)
                            .frame(width: 36, height: 32).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Antwort teilen")
                    Spacer()
                }.padding(.top, -4)
            }
        }
    }

    @ViewBuilder private func replyView(_ item: CCItem, streaming: Bool) -> some View {
        switch item.body {
        case .assistant(let text): CCMarkdownView(text: text, streaming: streaming)
        case .thinking(let text): if streaming || !text.isEmpty { CCThinking(text: text, live: streaming) }
        case .tool(let tool): CCToolCard(tool: tool)
        case .permission(let p): CCPermissionCard(permission: p)
        case .notice(let n): CCNoticeRow(notice: n, onLogin: { showLogin = true })
        case .usage(let u): CCUsageRow(usage: u)
        case .user: EmptyView()
        }
    }

    private var workingRow: some View {
        HStack(spacing: 10) {
            CCMark(size: 26, animating: true)
            if engine.pendingPermission != nil {
                Text("Wartet auf deine Freigabe").font(.footnote).foregroundStyle(DEVStyle.muted)
            } else if !engine.booted {
                Text("Claude Code startet …").font(.footnote).foregroundStyle(DEVStyle.muted)
            } else if !engine.retrying.isEmpty {
                Text(engine.retrying).font(.footnote).foregroundStyle(DEVStyle.amber)
            } else if let started = engine.turnStarted {
                TimelineView(.periodic(from: started, by: 1)) { ctx in
                    Text(elapsed(since: started, now: ctx.date)).font(.footnote.monospacedDigit()).foregroundStyle(DEVStyle.muted)
                }
            }
        }.padding(.top, 2)
    }
    private func elapsed(since: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(since)))
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }

    // MARK: reading a saved chat

    private var readingBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(DEVStyle.muted)
            Text("Nur lesen").font(.footnote.weight(.medium)).foregroundStyle(DEVStyle.muted)
            Spacer()
            if !engine.viewingItems.isEmpty {
                ShareLink(item: chatMarkdown) { Image(systemName: "square.and.arrow.up").font(.footnote.weight(.semibold)).frame(width: 36, height: 28).contentShape(Rectangle()) }
                    .accessibilityLabel("Chat als Markdown teilen")
            }
            Button("Zurück zum Chat") { engine.closeViewer() }.font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(DEVStyle.sidebar)
    }
    private var resumeBar: some View {
        Button {
            guard let url = engine.viewing else { return }
            switch engine.resume(url) {
            case .resumed: focused = true
            case .nextLaunch: alert = "Dieser Chat wird beim nächsten Start fortgesetzt. Schließe ClaudeDEV ganz (in der App-Übersicht nach oben wischen) und öffne die App neu."
            case .invalid: alert = "Dieser Chat kann nicht fortgesetzt werden."
            }
        } label: {
            Text("Diesen Chat fortsetzen").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(DEVStyle.accent, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(DEVStyle.canvas)
    }

    // MARK: composer

    private var canSend: Bool {
        (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty) && !importing
            && !engine.busy && engine.pendingPermission == nil && engine.blocker == nil
    }
    private var modeLabel: (String, String)? {
        if engine.allowAll && engine.permissionMode != "plan" { return ("Alles erlaubt", "checkmark.shield") }
        switch engine.permissionMode {
        case "plan": return ("Planen", "list.bullet.clipboard")
        case "acceptEdits": return ("Änderungen automatisch", "pencil.and.outline")
        default: return nil
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            composerHints
            VStack(alignment: .leading, spacing: 6) {
                if importing || !attachments.isEmpty { attachmentRow }
                TextField("Schreib Claude eine Nachricht …", text: $draft, axis: .vertical)
                    .font(.system(size: 17))
                    .lineLimit(1...8)
                    .focused($focused)
                    .submitLabel(.return)
                    .padding(.horizontal, 6).padding(.top, 6)
                    .accessibilityLabel("Nachricht")
                HStack(spacing: 6) {
                    plusMenu
                    if let mode = modeLabel {
                        Button { if engine.allowAll && engine.permissionMode != "plan" { engine.setAllowAll(false) } else { engine.setPermissionMode("default") } } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.1).font(.system(size: 11, weight: .semibold))
                                Text(mode.0).font(.system(size: 13, weight: .medium))
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(DEVStyle.accent)
                            .padding(.horizontal, 9).frame(height: 28)
                            .background(DEVStyle.accent.opacity(0.12), in: Capsule())
                        }.buttonStyle(.plain).accessibilityLabel("\(mode.0) ausschalten")
                    }
                    Spacer(minLength: 4)
                    Button { showModels = true } label: {
                        HStack(spacing: 3) {
                            Text(modelLabel).font(.system(size: 13)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }.foregroundStyle(DEVStyle.muted).padding(.horizontal, 6).frame(minHeight: 34).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    sendButton
                }
            }
            .padding(10)
            .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(DEVStyle.line, lineWidth: 1))
            .shadow(color: DEVStyle.shadow, radius: 10, y: 2)
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
        .background(DEVStyle.canvas)
    }

    /// The last launch ended badly: why, and the report to send.
    private func crashBanner(_ crash: CCCrash) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(DEVStyle.amber)
                VStack(alignment: .leading, spacing: 3) {
                    Text(crash.text).fixedSize(horizontal: false, vertical: true)
                    if crash.kind == .memory && !Entitlements.increasedMemory {
                        Text("Tipp: Signiere die App mit „Increased Memory Limit“, wenn dein Zertifikat das erlaubt.").foregroundStyle(DEVStyle.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Button { engine.dismissCrash() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(DEVStyle.muted).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Hinweis schließen")
            }
            if let report = engine.crashReport {
                ShareLink(item: report) { Label("Absturzbericht teilen", systemImage: "square.and.arrow.up").fontWeight(.medium) }.foregroundStyle(DEVStyle.accent)
            }
        }
        .font(.footnote).padding(12)
        .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DEVStyle.line))
    }

    @ViewBuilder private var composerHints: some View {
        if let crash = engine.crash { crashBanner(crash) }
        if case .exited(let why) = engine.state {
            Label(why, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(DEVStyle.amber).padding(.horizontal, 6)
        } else if engine.hasStarted, let b = engine.blocker {
            Label(b, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(DEVStyle.amber).padding(.horizontal, 6)
        } else if !engine.hasStarted, !engine.items.isEmpty, engine.pendingResume != nil {
            Label("Deine nächste Nachricht setzt diesen Chat fort.", systemImage: "arrow.uturn.forward").font(.footnote).foregroundStyle(DEVStyle.muted).padding(.horizontal, 6)
        }
        if !suggestions.isEmpty { suggestionRow }
    }

    // MARK: slash commands

    /// What the app does itself, then what Claude Code reports.
    private static let ownCommands = ["new": "Neuer Chat", "model": "Modell wählen", "plan": "Planen-Modus an oder aus", "login": "Anmelden"]
    private var suggestions: [(name: String, help: String)] {
        guard draft.hasPrefix("/"), !draft.contains(" "), !draft.contains("\n"), !engine.busy else { return [] }
        let typed = draft.dropFirst().lowercased()
        let own = Self.ownCommands.sorted { $0.key < $1.key }.map { (name: $0.key, help: $0.value) }
        let reported = engine.commands.filter { Self.ownCommands[$0] == nil && $0 != "clear" }.sorted().map { (name: $0, help: engine.help(for: $0)) }
        return Array((own + reported).filter { typed.isEmpty || $0.name.lowercased().hasPrefix(typed) }.prefix(30))
    }
    private var suggestionRow: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(suggestions, id: \.name) { s in
                    Button { draft = "/" + s.name; if Self.ownCommands[s.name] != nil { send() } else { draft += " " } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("/" + s.name).font(.system(size: 15, weight: .medium, design: .monospaced))
                            if !s.help.isEmpty { Text(s.help).font(.caption).foregroundStyle(DEVStyle.muted).lineLimit(1) }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 6)
        }
        .frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
        .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DEVStyle.line))
    }

    private var attachmentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if importing { HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Wird geladen …").font(.caption) }.padding(8) }
                ForEach(attachments, id: \.path) { a in
                    ZStack(alignment: .topTrailing) {
                        if a.isImage { CCThumbnail(path: a.path, side: 58, radius: 10) }
                        else {
                            VStack(spacing: 4) {
                                Image(systemName: "doc").font(.system(size: 18))
                                Text((a.path as NSString).lastPathComponent).font(.system(size: 10)).lineLimit(1)
                            }.foregroundStyle(DEVStyle.muted).frame(width: 96, height: 58)
                                .background(DEVStyle.bubble, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        Button { attachments.removeAll { $0.path == a.path } } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 18)).symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color.black.opacity(0.6))
                        }.buttonStyle(.plain).offset(x: 6, y: -6).accessibilityLabel("Anhang entfernen")
                    }.padding(.top, 6).padding(.trailing, 6)
                }
            }.padding(.horizontal, 4)
        }
    }

    private var plusMenu: some View {
        Menu {
            Button { showFiles = true } label: { Label("Datei hochladen", systemImage: "paperclip") }
            Button { showPhotos = true } label: { Label("Foto auswählen", systemImage: "photo") }
            Divider()
            Button { engine.setPermissionMode(engine.permissionMode == "plan" ? "default" : "plan") } label: {
                Label(engine.permissionMode == "plan" ? "Planen-Modus aus" : "Planen-Modus", systemImage: "list.bullet.clipboard")
            }
            if !engine.allowAll {
                Button { engine.setPermissionMode(engine.permissionMode == "acceptEdits" ? "default" : "acceptEdits") } label: {
                    Label(engine.permissionMode == "acceptEdits" ? "Änderungen wieder bestätigen" : "Änderungen automatisch annehmen", systemImage: "pencil.and.outline")
                }
            }
            Button { if engine.allowAll { engine.setAllowAll(false) } else { askAllowAll = true } } label: {
                Label(engine.allowAll ? "Wieder vorher fragen" : "Alles erlauben", systemImage: "checkmark.shield")
            }
            Divider()
            Button { showModels = true } label: { Label("Modell wählen", systemImage: "cpu") }
            Button { openDestination(.dev) } label: { Label("Projekte", systemImage: "folder") }
            if !engine.items.isEmpty {
                Divider()
                ShareLink(item: chatMarkdown) { Label("Chat als Markdown teilen", systemImage: "square.and.arrow.up") }
            }
        } label: {
            Image(systemName: "plus").font(.system(size: 18, weight: .medium)).foregroundStyle(DEVStyle.muted)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(DEVStyle.line))
                .contentShape(Circle())
        }
        .accessibilityLabel("Mehr")
        .disabled(importing)
    }

    @ViewBuilder private var sendButton: some View {
        if engine.busy {
            Button { engine.stop() } label: {
                Image(systemName: "stop.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(DEVStyle.canvas)
                    .frame(width: 34, height: 34).background(DEVStyle.ink, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Stopp")
        } else {
            Button { send() } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(canSend ? DEVStyle.accent : DEVStyle.muted.opacity(0.45), in: Circle())
            }.buttonStyle(.plain).disabled(!canSend).accessibilityLabel("Senden")
        }
    }

    // MARK: actions

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if runOwnCommand(text) { return }
        guard canSend else { return }
        if let name = Self.commandName(text), !engine.commands.isEmpty ? !engine.commands.contains(name) : !["compact", "context", "cost", "usage"].contains(name) {
            alert = "„/\(name)“ gibt es im Chat nicht" + (engine.commands.isEmpty ? ", solange Claude Code noch nicht läuft. Schick zuerst eine Nachricht." : ". Tippe „/“, um alle Befehle zu sehen; der Rest geht im Terminal (Menü).")
            return
        }
        if engine.send(text, attachments: attachments) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            draft = ""
            savedDraft = ""
            attachments = []
            atBottom = true
            scrollRequest += 1
        }
    }
    /// "/compact kurz" → "compact". A path ("/Users/…") or a lone slash is ordinary text.
    static func commandName(_ text: String) -> String? {
        guard let r = text.range(of: #"^/[A-Za-z][A-Za-z0-9:_-]*(?=\s|$)"#, options: .regularExpression) else { return nil }
        return String(text[r].dropFirst())
    }
    private func runOwnCommand(_ text: String) -> Bool {
        guard !text.contains(" "), let name = Self.commandName(text) else { return false }
        switch name {
        case "new", "clear", "reset": guard !engine.busy else { return true }; draft = ""; newChat()
        case "model": draft = ""; showModels = true
        case "plan": draft = ""; engine.setPermissionMode(engine.permissionMode == "plan" ? "default" : "plan")
        case "login": draft = ""; showLogin = true
        case "resume": draft = ""; openDrawer()
        default: return false
        }
        return true
    }
    private func newChat() {
        guard !engine.busy else { return }
        closeDrawer()
        if engine.isExited { alert = "Claude Code läuft nicht mehr. Schließe ClaudeDEV ganz und öffne die App neu, dann beginnt ein neuer Chat."; return }
        engine.newChat()
        draft = ""
        savedDraft = ""
        attachments = []
        focused = false
    }
    private func openTerminal() {
        closeDrawer()
        if TerminalSession.shared.started {
            alert = engine.hasStarted
                ? "Der Chat nutzt Claude Code gerade. Das Terminal gibt es erst nach einem Neustart von ClaudeDEV, bevor du eine Nachricht schickst."
                : "Claude Code läuft schon im Terminal."
            if !engine.hasStarted { showTerminal = true }
            return
        }
        guard engine.claudeApp != nil else { showApps = true; return }
        guard JITBootstrap.ready else { alert = "Bitte zuerst JIT aktivieren."; return }
        showTerminal = true
    }
    private func openDrawer() { focused = false; withAnimation(.easeOut(duration: 0.25)) { drawerOpen = true } }
    private func closeDrawer() { withAnimation(.easeOut(duration: 0.25)) { drawerOpen = false } }

    private func importFiles(_ urls: [URL]) {
        importing = true
        Task {
            let result = await Task.detached { DEVAttachments.copy(urls) }.value
            let images = Set(["jpg", "jpeg", "png", "gif", "webp"])
            for p in result.paths { attachments.append(.init(path: p, isImage: images.contains((p as NSString).pathExtension.lowercased()))) }
            importing = false
            if result.failed > 0 { alert = "\(result.failed) Datei(en) konnten nicht geladen werden (höchstens 10 auf einmal, je 50 MB)." }
        }
    }
    private func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photos = []
        importing = true
        Task {
            let result = await Screenshots.save(items)
            attachments.append(contentsOf: result.paths.map { .init(path: $0, isImage: true) })
            importing = false
            if result.failed > 0 { alert = "\(result.failed) Bild(er) konnten nicht geladen werden." }
        }
    }
}

/// Opens at the newest message; a chat that is shorter than the screen starts at the top.
private struct CCStartAtEnd: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment) }
        else { content.defaultScrollAnchor(.bottom) }
    }
}

private struct CCBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct CopyButton: View {
    let text: String
    @State private var copied = false
    init(text: String) { self.text = text }
    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 14)).foregroundStyle(DEVStyle.muted)
                .frame(width: 36, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(copied ? "Kopiert" : "Antwort kopieren")
    }
}

// MARK: - Side menu

struct CCSession: Identifiable, Sendable, Equatable {
    let url: URL
    let date: Date
    let title: String
    var id: URL { url }
    var project: String { CCTranscript.project(folder: url.deletingLastPathComponent().lastPathComponent) }
    static func load(root: URL, limit: Int) -> [CCSession] {
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
        var found: [(URL, Date)] = []
        var visited = 0
        while let url = e?.nextObject() as? URL, visited < 5000 {
            visited += 1
            guard url.pathExtension == "jsonl", UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
                  CCTranscript.inside(url, root: root),
                  let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]), v.isRegularFile == true else { continue }
            found.append((url, v.contentModificationDate ?? .distantPast))
        }
        return found.sorted { $0.1 > $1.1 }.prefix(limit).compactMap { url, date in
            guard let title = CCTranscript.title(url) else { return nil } // empty sessions are not listed
            return CCSession(url: url, date: date, title: title)
        }
    }
}

@MainActor
struct CCDrawer: View {
    let close: () -> Void
    let openDestination: (RootView.Tab) -> Void
    let newChat: () -> Void
    let openSettings: () -> Void
    let openTerminal: () -> Void
    @ObservedObject private var engine = ClaudeEngine.shared
    @AppStorage("claudedev.name") private var name = ""
    @State private var sessions: [CCSession] = []
    @State private var loaded = false
    @State private var search = ""
    @State private var tools = false
    @State private var deleting: CCSession?
    init(close: @escaping () -> Void, openDestination: @escaping (RootView.Tab) -> Void, newChat: @escaping () -> Void,
         openSettings: @escaping () -> Void, openTerminal: @escaping () -> Void) {
        self.close = close; self.openDestination = openDestination; self.newChat = newChat
        self.openSettings = openSettings; self.openTerminal = openTerminal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ClaudeDEV").font(.system(size: 28, weight: .semibold, design: .serif))
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Button { newChat() } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 28, height: 28).background(DEVStyle.accent, in: Circle())
                            Text("Neuer Chat").font(.system(size: 16, weight: .medium))
                            Spacer()
                        }.padding(.horizontal, 12).frame(minHeight: 46).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(engine.busy)
                    row("Projekte", "folder") { close(); openDestination(.dev) }
                    sectionTitle("Chats")
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(DEVStyle.muted)
                        TextField("Chats suchen", text: $search).font(.system(size: 15))
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .background(DEVStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 4).padding(.bottom, 6)
                    if !loaded {
                        HStack { Spacer(); CCMark(size: 26, animating: true); Spacer() }.padding()
                    } else if filtered.isEmpty {
                        Text(search.isEmpty ? "Noch keine Chats." : "Nichts gefunden.").font(.footnote).foregroundStyle(DEVStyle.muted).padding(12)
                    }
                    ForEach(filtered) { s in
                        let current = s.url.deletingPathExtension().lastPathComponent.lowercased() == engine.sessionID?.lowercased() && engine.viewing == nil
                        let open = engine.viewing == s.url
                        Button {
                            close()
                            if current { engine.closeViewer() } else { engine.open(s.url) }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.title).font(.system(size: 15)).lineLimit(1)
                                Text(s.project + " · " + s.date.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "de_DE"))))
                                    .font(.system(size: 12)).foregroundStyle(DEVStyle.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(current || open ? DEVStyle.bubble : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { close(); engine.open(s.url) } label: { Label("Ansehen", systemImage: "eye") }
                            ShareLink(item: s.url) { Label("Verlauf teilen (JSONL)", systemImage: "square.and.arrow.up") }
                            if !current { Button(role: .destructive) { deleting = s } label: { Label("Löschen", systemImage: "trash") } }
                        }
                    }
                    sectionTitle("Werkzeuge")
                    row("Terminal", "terminal") { openTerminal() }
                    row("Build & Tests", "hammer") { close(); openDestination(.dev) }
                    DisclosureGroup(isExpanded: $tools) {
                        row("API-Chat", "network") { close(); openDestination(.chat) }
                        row("Virtuelle Macs", "macwindow") { close(); openDestination(.macs) }
                        row("Installieren", "arrow.down.circle") { close(); openDestination(.install) }
                        row("Foundry-Einstellungen", "slider.horizontal.3") { close(); openDestination(.settings) }
                    } label: {
                        Label("Foundry", systemImage: "shippingbox").font(.system(size: 16)).foregroundStyle(DEVStyle.ink)
                    }
                    .tint(DEVStyle.muted)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                }
                .padding(.horizontal, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            Rectangle().fill(DEVStyle.line).frame(height: 1)
            Button { close(); openSettings() } label: {
                HStack(spacing: 12) {
                    Text(String((name.isEmpty ? "Du" : name).prefix(1)).uppercased())
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(DEVStyle.accent.opacity(0.85), in: Circle())
                    Text(name.isEmpty ? "Einstellungen" : name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                    Spacer()
                    Image(systemName: "gearshape").font(.system(size: 18)).foregroundStyle(DEVStyle.muted)
                }
                .padding(.horizontal, 20).frame(minHeight: 60).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Einstellungen")
        }
        .task {
            let root = ClaudeEngine.transcriptRoot
            sessions = await Task.detached { CCSession.load(root: root, limit: 60) }.value
            loaded = true
        }
        .confirmationDialog("Chat endgültig löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { s in
            Button("Löschen", role: .destructive) { if engine.delete(s.url) { sessions.removeAll { $0.id == s.id } } }
        } message: { s in Text("„\(s.title)“ wird von diesem iPhone entfernt. Das lässt sich nicht rückgängig machen.") }
    }
    private var filtered: [CCSession] {
        search.isEmpty ? sessions : sessions.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.project.localizedCaseInsensitiveContains(search) }
    }
    private func sectionTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(DEVStyle.muted)
            .padding(.horizontal, 12).padding(.top, 18).padding(.bottom, 6)
    }
    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(DEVStyle.muted).frame(width: 28)
                Text(title).font(.system(size: 16))
                Spacer()
            }.padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: - Model sheet

struct CCModelSheet: View {
    @ObservedObject private var engine = ClaudeEngine.shared
    @Environment(\.dismiss) private var dismiss
    init() {}
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(CCModels.choices(engine.models)) { c in
                        Button {
                            engine.setModel(c.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.title).font(.system(size: 16, weight: .medium)).foregroundStyle(DEVStyle.ink)
                                    Text(c.detail).font(.system(size: 13)).foregroundStyle(DEVStyle.muted)
                                }
                                Spacer()
                                if engine.selectedModel == c.id { Image(systemName: "checkmark").foregroundStyle(DEVStyle.accent).font(.system(size: 15, weight: .semibold)) }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(DEVStyle.surface)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if !engine.activeModel.isEmpty { Text("Gerade aktiv: \(engine.activeModel)") }
                        Text("Der Wechsel gilt ab der nächsten Nachricht. Welche Modelle gehen, hängt von deinem Claude-Konto ab.")
                    }.font(.footnote)
                }
            }
            .scrollContentBackground(.hidden).background(DEVStyle.canvas)
            .navigationTitle("Modell").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(DEVStyle.accent)
    }
}

// MARK: - Sign-in help

struct CCLoginSheet: View {
    let openTerminal: () -> Void
    @ObservedObject private var engine = ClaudeEngine.shared
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var saved = DEVKeychain.read(ClaudeEngine.tokenAccount)?.isEmpty == false
    init(openTerminal: @escaping () -> Void) { self.openTerminal = openTerminal }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Claude Code braucht einmal deine Anmeldung bei Claude. Es gibt zwei Wege.").font(.subheadline)
                }
                Section("Weg 1: Im Terminal anmelden") {
                    Text("1. ClaudeDEV ganz schließen und neu öffnen (noch keine Nachricht schicken).\n2. Hier „Terminal öffnen“ tippen.\n3. Im Terminal `/login` eingeben und den Schritten folgen.\n4. ClaudeDEV wieder ganz schließen und neu öffnen. Ab dann geht der Chat.")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Button("Terminal öffnen") { openTerminal() }
                        .disabled(engine.hasStarted)
                    if engine.hasStarted {
                        Text("In diesem App-Start lief Claude Code schon im Chat. Erst ClaudeDEV neu starten.").font(.caption).foregroundStyle(DEVStyle.amber)
                    }
                }
                Section {
                    Text("Am Computer im Terminal `claude setup-token` ausführen und den angezeigten Schlüssel hier einfügen. Er bleibt nur auf diesem iPhone im Schlüsselbund.")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    SecureField("sk-ant-oat…", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(saved ? "Schlüssel ersetzen" : "Schlüssel sichern") {
                        if DEVKeychain.write(ClaudeEngine.tokenAccount, token) { saved = !token.isEmpty; token = "" }
                    }.disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                    if saved {
                        Button("Schlüssel entfernen", role: .destructive) { DEVKeychain.write(ClaudeEngine.tokenAccount, ""); saved = false }
                    }
                } header: { Text("Weg 2: Mit Schlüssel") } footer: {
                    Text(engine.hasStarted ? "Gilt ab dem nächsten Start von ClaudeDEV." : "Gilt ab deiner nächsten Nachricht.")
                }
            }
            .scrollContentBackground(.hidden).background(DEVStyle.canvas)
            .navigationTitle("Anmelden").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .tint(DEVStyle.accent)
    }
}
